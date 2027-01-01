"""Tests for GuideFusion outside the game. Requires: pip install lupa

    python tests/run_tests.py                 logic only
    python tests/run_tests.py <RXPGuides dir>  also against real RestedXP code and guides
"""
from __future__ import annotations

import base64
import re
import struct
import sys
import time
import zlib
from concurrent.futures import ProcessPoolExecutor
from pathlib import Path
from typing import Any

import lupa.lua51 as lua51

ROOT = Path(__file__).resolve().parent.parent
TESTS = ROOT / "tests"

LOAD = """
function LOAD(source, name, addonName, ns)
    local chunk = assert(loadstring(source, "@" .. name))
    local ok, err = xpcall(function() return chunk(addonName, ns) end,
        function(m) return tostring(m) .. "\\n" .. debug.traceback() end)
    if not ok then error(err, 0) end
end
"""

RXP_SETUP = """
setmetatable(_G, { __index = function(_, key)
    if key == "RXP" or key == "RXPData" or key == "RXPCData" or key == "Questie" or key == "QuestieLoader"
        or key == "C_EncodingUtil" or key == "WeakAuras" or key == "GuideFusionDB" or key == "GuideFusionRoutes" or key == "GuideFusionWindow" then
        return nil
    end
    if type(key) == "string" and key:match("^[A-Z][A-Z0-9_]+$") then return key end
    return MOCK_INERT
end })
RAID_CLASS_COLORS = setmetatable({}, { __index = function() return { r = 1, g = 1, b = 1, colorStr = "ffffffff" } end })
NUM_BAG_SLOTS, NUM_BANKBAGSLOTS, MAX_PLAYER_LEVEL = 4, 6, 60
RXPData = {}
RXPCData = { guideMetaData = { enabledDungeons = { Horde = {}, Alliance = {} }, dungeonGuides = {},
    enableGroupQuests = { Horde = {}, Alliance = {} } }, guideProgress = {}, stepSkip = {}, completedWaypoints = {} }
RXPNS = {
    ui = MOCK_INERT, v2 = MOCK_INERT, UnitName = UnitName,
    GetV1Texture = function() return "" end, GetV1ThemeTexture = function() return "" end,
    GetBankContainers = function() return {} end,
}
"""

RXP_FILES = [
    "Locale.lua", "Communications.lua", "RXPGuides.lua", "GuideWindow.lua", "DB/shared.lua",
    "DB/forever/flightData.lua", "DB/forever/quest.lua", "DB/forever/db.lua", "DB/questDB.lua",
    "map.lua", "functions.lua", "GuideLoader.lua",
]

# RestedXP's settings panel is UI heavy, so its defaults are replaced here.
RXP_SETTINGS = """
RXPNS.settings = { profile = { enableXpStepSkipping = false, xprate = 1, phase = 6, season = 0, dungeons = {} },
    ReplaceColors = function(value) return value end }
RXPNS.addonLoaded = true
RXPNS.LookupItemName = function(id) return "Item " .. tostring(id) end
RXPNS.errorLog = {}
RXPNS.error = function(message) table.insert(RXPNS.errorLog, message) end
"""


def new_runtime(player: str = "") -> Any:
    # latin-1 maps every byte to itself, so packed map data survives.
    lua = lua51.LuaRuntime(encoding="latin-1")
    lua.execute(LOAD)
    lua.execute(player)
    lua.execute((TESTS / "wow_mock.lua").read_bytes().decode("latin-1"))
    install_client_helpers(lua)
    return lua


def load_file(lua: Any, path: Path, addon: str, namespace: str) -> None:
    source = path.read_bytes().removeprefix(b"\xef\xbb\xbf").decode("latin-1")
    lua.globals().LOAD(source, path.name, addon, lua.globals()[namespace])


def read_cbor(lua: Any, data: bytes) -> Any:
    """The part of CBOR (RFC 8949) that QuestieDB uses."""
    position = 0

    def take(count: int) -> bytes:
        nonlocal position
        position += count
        return data[position - count:position]

    def read() -> Any:
        head = take(1)[0]
        kind, info = head >> 5, head & 31
        if kind == 7:
            if info in (25, 26, 27):
                return struct.unpack({25: ">e", 26: ">f", 27: ">d"}[info], take({25: 2, 26: 4, 27: 8}[info]))[0]
            return {20: False, 21: True}.get(info)
        size = info if info < 24 else int.from_bytes(take(1 << (info - 24)), "big")
        if kind == 0:
            return size
        if kind == 1:
            return -1 - size
        if kind in (2, 3):
            return take(size).decode("latin-1")
        table = lua.table()
        for index in range(1, size + 1):
            key = index if kind == 4 else read()
            value = read()
            if value is not None:
                table[key] = value
        return table

    return read()


def load_questiedb(lua: Any, folder: Path) -> None:
    """The real QuestieDB. Its data are metadata lines of the TOC."""
    toc = next(folder.glob("*.toc")).read_bytes().decode("latin-1").replace("\r", "").split("\n")
    metadata = dict(line[3:].split(": ", 1) for line in toc if line.startswith("## ") and ": " in line)
    lua.globals().PY_METADATA = lambda key: metadata.get(key)
    lua.execute("""
        QDB = {}
        local original = C_AddOns.GetAddOnMetadata
        C_AddOns.GetAddOnMetadata = function(addon, key)
            if addon == "QuestieDB" then return PY_METADATA(key) end
            return original(addon, key)
        end
    """)
    for line in toc:
        if line.strip() and not line.startswith("#"):
            load_file(lua, folder / line.strip().replace("\\", "/"), "QuestieDB", "QDB")


def load_journal(lua: Any, folder: Path) -> None:
    """The real DungeonJournal, apart from the library for its exports."""
    lua.execute("FDJNS, ForeverDungeonJournalDB, ForeverDungeonJournalCharacterDB = {}, {}, {}")
    for line in (folder / "ForeverDungeonJournal.toc").read_bytes().removeprefix(b"\xef\xbb\xbf").decode("latin-1").splitlines():
        if line.strip() and not line.startswith("#") and "LibDeflate" not in line:
            load_file(lua, folder / line.strip().replace("\\", "/"), "ForeverDungeonJournal", "FDJNS")


# What Polestar's core needs from the client before it can start.
POLESTAR_SETUP = """
    DONE, LOG, ITEMS = {}, {}, {}
    local nothing = { __index = function() return function() return nil end end }
    C_QuestLog = setmetatable({
        GetNumQuestLogEntries = function() return #LOG, #LOG end,
        GetInfo = function(i) return LOG[i] and { questID = LOG[i], title = "Quest " .. LOG[i], isHeader = false, level = 5 } end,
        IsQuestFlaggedCompleted = function(id) return DONE[id] == true end, IsOnQuest = function(id) return tContains(LOG, id) end,
        IsComplete = function() return false end, GetQuestObjectives = function() return {} end,
    }, nothing)
    C_Item = setmetatable({
        GetItemCount = function(id) return ITEMS[id] or 0 end, GetItemNameByID = function(id) return "Item " .. id end,
        GetItemSpell = function(id) return "Spell " .. id end, GetItemIconByID = function(id) return id end,
    }, nothing)
    GetItemCount = C_Item.GetItemCount
    function UnitXP() return 0 end
    function UnitXPMax() return 5000 end
    function GetMoney() return 100 end
    C_SkillInfo = setmetatable({}, nothing)
    PSNS = {}
"""
POLESTAR_LOGIN = """
    for _, event in ipairs({ "ADDON_LOADED", "PLAYER_LOGIN" }) do
        for _, frame in ipairs(ALL_FRAMES) do
            if frame.scripts.OnEvent then frame.scripts.OnEvent(frame, event, "Polestar") end
        end
    end
"""
# The quest details of the client, where Polestar puts a button of its own.
QUEST_DETAILS = """
    local details = CreateFrame("Frame")
    details.BackFrame = CreateFrame("Frame", nil, details)
    details.BackFrame.BackButton = CreateFrame("Button", nil, details.BackFrame)
    QuestMapFrame = { DetailsFrame = details }
    Menu, MenuUtil = { ModifyMenu = function() end }, { CreateContextMenu = function() end }
    PSNS.UI = PSNS.UI or {}
    PSNS.GamepadUI = function() return false end
"""


def load_polestar(lua: Any, folder: Path, faction: str) -> None:
    """The real core of Polestar with its real guides, without its windows."""
    lua.execute((TESTS / "frame_mock.lua").read_bytes().decode("latin-1"))
    lua.execute(POLESTAR_SETUP)
    load_file(lua, folder / "ClientInfo.lua", "Polestar", "PSNS")
    for name in re.findall(r'<Script file="([^"]+)"', (folder / "Core/Core.xml").read_text(encoding="utf-8")):
        load_file(lua, folder / "Core" / name, "Polestar", "PSNS")
    for pack in ("Polestar_Guides", f"Polestar_Guides_{faction}"):
        for line in (folder.parent / pack / f"{pack}.toc").read_bytes().decode("latin-1").splitlines():
            if line.strip().endswith(".lua") and not line.startswith("#"):
                load_file(lua, folder.parent / pack / line.strip(), pack, "PSNS")
    lua.execute(POLESTAR_LOGIN)


def install_client_helpers(lua: Any) -> None:
    """Decompression, a clock and real zone bounds, which the router needs."""
    g = lua.globals()
    g.PY_BASE64 = lambda text: base64.b64decode(text).decode("latin-1")
    g.PY_INFLATE = lambda text: zlib.decompress(text.encode("latin-1")).decode("latin-1")
    g.PY_BASE64_ENCODE = lambda text: base64.b64encode(text.encode("latin-1")).decode("latin-1")
    g.PY_DEFLATE = lambda text: zlib.compress(text.encode("latin-1")).decode("latin-1")
    g.PY_CBOR = lambda text: read_cbor(lua, text.encode("latin-1"))
    g.PY_AND = lambda a, b: int(a) & int(b)
    g.PY_OR = lambda a, b: int(a) | int(b)
    g.PY_XOR = lambda a, b: int(a) ^ int(b)
    g.PY_CLOCK = lambda: time.perf_counter() * 1000
    lua.execute("""
        C_EncodingUtil = { DecodeBase64 = function(text) return PY_BASE64(text) end,
            DecompressString = function(text) return PY_INFLATE(text) end }
        C_EncodingUtil.EncodeBase64 = function(text) return PY_BASE64_ENCODE(text) end
        C_EncodingUtil.CompressString = function(text) return PY_DEFLATE(text) end
        C_EncodingUtil.DeserializeCBOR = function(text) return PY_CBOR(text) end
        Enum.CompressionMethod = { Zlib = 1 }
        bit.band, bit.bor, bit.bxor = PY_AND, PY_OR, PY_XOR
        function BNGetInfo() return 1, MOCK_ACCOUNT end
        MOCK_ACCOUNT = "Tester#1234"
        function issecretvalue() return false end
        debugprofilestop = function() return PY_CLOCK() end
    """)
    lua.execute((TESTS / "zone_bounds.lua").read_text(encoding="utf-8"))


def load_guidefusion(lua: Any) -> None:
    lua.execute((TESTS / "frame_mock.lua").read_bytes().decode("latin-1"))
    lua.execute("GF = {}")
    toc = (ROOT / "GuideFusion.toc").read_bytes().decode("latin-1").splitlines()
    for line in toc:
        if line.strip() and not line.startswith("##"):
            load_file(lua, ROOT / line.strip().replace("\\", "/"), "GuideFusion", "GF")


def test_release_notes() -> None:
    """Every version of the changelog has its place on the page "What's new", in both languages."""
    root = Path(__file__).resolve().parent.parent
    logged = [line[3:].removesuffix("-alpha") for line in (root / "CHANGELOG.md").read_text("utf-8").splitlines()
              if line.startswith("## ")]
    texts = {}
    for language in ("enUS", "deDE"):
        lua = lua51.LuaRuntime()
        notes = lua.eval("function(source, language) GetLocale = function() return language end "
                         "local ns = {} assert(loadstring(source))('GuideFusion', ns) return ns.ReleaseNotes end")(
            (root / "Data" / "ReleaseNotes.lua").read_text("utf-8"), language)
        versions = [release.version for release in notes.values()]
        assert len(set(versions)) == len(versions), "a version twice"
        assert set(logged) - {"Unreleased"} <= set(versions), set(logged) - set(versions)
        assert len(versions) - len(set(logged) - {"Unreleased"}) == ("Unreleased" in logged), "notes without a changelog"
        texts[language] = [(news.title, news.text) for release in notes.values() for kind in ("new", "changed", "fixed", "note")
                           if release[kind] for news in release[kind].values()]
        assert all(title and text for title, text in texts[language])
    assert len(texts["enUS"]) == len(texts["deDE"]) and not set(t for _, t in texts["enUS"]) & set(t for _, t in texts["deDE"])


def test_polestar_names(polestar: Path) -> None:
    """Every frame of Polestar that is put away exists there under this name."""
    adapter = (Path(__file__).resolve().parent.parent / "Sources" / "Polestar.lua").read_text("utf-8")
    source = "".join(path.read_text("utf-8", "replace") for path in polestar.rglob("*.lua"))
    names = set(re.findall(r'"(Polestar[A-Z][A-Za-z]+)"', adapter))
    assert "PolestarQuestItemButton" in names
    missing = sorted(name for name in names if f'"{name}' not in source)
    assert not missing, missing


def test_logic() -> None:
    lua = new_runtime()
    load_guidefusion(lua)
    lua.execute((TESTS / "logic_tests.lua").read_bytes().decode("latin-1"))
    print("logic: ok")


def test_restedxp(rxp: Path, title: str, player: str, guides: list[str], script: str = "restedxp_tests.lua",
                  needs_quests: bool = False) -> None:
    lua = new_runtime(player)
    lua.execute(RXP_SETUP)
    for name in RXP_FILES:
        load_file(lua, rxp / name, "RXPGuides", "RXPNS")
    lua.execute(RXP_SETTINGS)
    for name in guides:
        load_file(lua, rxp / "Guides/forever" / name, "RXPGuides", "RXPNS")
    quests = rxp.parent / "QuestieDB"
    if needs_quests and quests.is_dir():
        load_questiedb(lua, quests)
    if script == "journal_tests.lua":
        journal = rxp.parent / "ForeverDungeonJournal"
        if not journal.is_dir():
            print(f"\n== {title}: skipped, DungeonJournal is not installed")
            return
        load_journal(lua, journal)
    load_guidefusion(lua)
    if script == "party_tests.lua":  # a second player with everything of their own
        lua.execute('GF.Settings.Set("motion", false) GF1 = GF')
        load_guidefusion(lua)
    lua.execute('GF.Settings.Set("motion", false)')  # no clock runs here, everything is there at once
    print(f"\n== {title}", flush=True)
    lua.execute((TESTS / script).read_bytes().decode("latin-1"))


def test_alone(rxp: Path, title: str, player: str) -> None:
    """Without RestedXP and its libraries."""
    lua = new_runtime(player)
    lua.execute(RXP_SETUP.replace('key == "RXP"', 'key == "RXP" or key == "LibStub"'))
    lua.execute("RXPNS, RXPData, RXPCData = nil, nil, nil")
    load_questiedb(lua, rxp.parent / "QuestieDB")
    if (rxp.parent / "ForeverDungeonJournal").is_dir():
        load_journal(lua, rxp.parent / "ForeverDungeonJournal")
    lua.execute("LibStub = nil")
    load_guidefusion(lua)
    lua.globals().RELOAD = lambda: load_guidefusion(lua)
    lua.execute('GF.Settings.Set("motion", false)')
    print(f"\n== {title}", flush=True)
    lua.execute((TESTS / "alone_tests.lua").read_bytes().decode("latin-1"))


def test_polestar(rxp: Path, title: str, player: str, faction: str, guides: list[str]) -> None:
    """Polestar with the given guides of RestedXP, or alone without any."""
    lua = new_runtime(player)
    if guides:
        lua.execute(RXP_SETUP.replace('key == "RXP"', 'key == "RXP" or tostring(key):find("^Polestar")'))
        for name in RXP_FILES:
            load_file(lua, rxp / name, "RXPGuides", "RXPNS")
        lua.execute(RXP_SETTINGS)
        for name in guides:
            load_file(lua, rxp / "Guides/forever" / name, "RXPGuides", "RXPNS")
    else:
        lua.execute(RXP_SETUP.replace('key == "RXP"', 'key == "RXP" or key == "LibStub" or tostring(key):find("^Polestar")'))
        lua.execute("RXPNS, RXPData, RXPCData = nil, nil, nil")
    load_questiedb(lua, rxp.parent / "QuestieDB")
    load_polestar(lua, rxp.parent / "Polestar", faction)
    load_file(lua, rxp.parent / "Polestar/QoL/QoL.lua", "Polestar", "PSNS")
    lua.execute('''debugstack = function(level, count)
        local lines = {}
        for i = level, level + (count or 1) - 1 do
            local info = debug.getinfo(i + 1, "S")
            if info then lines[#lines + 1] = "[" .. info.source:sub(2) .. "]:1: in function" end
        end
        return table.concat(lines, "\\n")
    end''')
    lua.execute("PSNS.Nav = { RegisterModule = function(module) PSNS.Nav.tick = module end, HandedOff = function() return false end }")
    load_file(lua, rxp.parent / "Polestar/Nav/Alerts.lua", "Polestar", "PSNS")
    lua.execute("SlashCmdList = { POLESTAR = PSNS.RunCommand }")
    def load_menu(on_login):
        lua.globals().ON_LOGIN = on_login
        lua.execute("PSNS.OnLogin, PSNS.UI, PSNS.GamepadUI = ON_LOGIN, PSNS.UI or {}, PSNS.GamepadUI or function() return false end PSNS.Hook = PSNS.Hook or function(_, run) return run end")
        load_file(lua, rxp.parent / "Polestar/UI/GameMenu.lua", "Polestar", "PSNS")
    lua.globals().LOAD_POLESTAR_MENU = load_menu
    if not guides:
        lua.execute("LibStub = nil")
    load_guidefusion(lua)
    lua.execute(QUEST_DETAILS)
    load_file(lua, rxp.parent / "Polestar/UI/QuestLinks.lua", "Polestar", "PSNS")
    lua.execute('GF.Settings.Set("motion", false)')
    print(f"\n== {title}", flush=True)
    lua.execute((TESTS / "polestar_tests.lua").read_bytes().decode("latin-1"))


HORDE = 'PLAYER = { faction = "Horde", race = "Orc", class = "WARRIOR", level = 12 }'
ALLIANCE = 'PLAYER = { faction = "Alliance", race = "Human", class = "MAGE", level = 11 }'
EXTRA = ["Forever-0.5.lua", "Forever-Attunements.lua"]


def test_imports() -> None:
    """Every module a file uses has to be taken from the addon table. The mocks answer to any
    unknown name, so running the code does not reveal this; the game would raise an error."""
    files = {path: re.sub(r'"[^"\n]*"|--[^\n]*', "", path.read_text(encoding="utf-8"))
             for folder in ("Core", "Sources", "Routes", "UI") for path in (ROOT / folder).glob("*.lua")}
    modules = {name for code in files.values() for name in re.findall(r"\bns\.([A-Z]\w*)\s*=", code)} | {"L"}
    for path, code in files.items():
        known = {name.strip() for line in re.findall(r"\blocal (?:function )?([\w, ]+)", code) for name in line.split(",")}
        missing = {name for name in re.findall(r"(?<![\w.:])([A-Z]\w*)(?=[.:\[])", code) if name in modules} - known
        assert not missing, f"{path.name} uses {sorted(missing)} without taking it from ns"
    print("imports: ok")


def global_names(chunk: bytes) -> set[str]:
    """Names of all globals a compiled Lua 5.1 chunk reads or writes."""
    int_size, size_size, code_size, number_size = chunk[7:11]
    at = 12
    names: set[str] = set()

    def take(count: int) -> bytes:
        nonlocal at
        at += count
        return chunk[at - count:at]

    def number(size: int) -> int:
        return int.from_bytes(take(size), "little")

    def text() -> str:
        return take(number(size_size))[:-1].decode("utf-8", "replace")

    def function() -> None:
        text()
        take(2 * int_size + 4)
        code = [number(code_size) for _ in range(number(int_size))]
        constants: list[str | None] = []
        for _ in range(number(int_size)):
            kind = take(1)[0]
            if kind == 4:
                constants.append(text())
                continue
            take({0: 0, 1: 1, 3: number_size}[kind])
            constants.append(None)
        for word in code:
            if word & 63 in (5, 7):  # GETGLOBAL, SETGLOBAL
                names.add(constants[word >> 14] or "")
        for _ in range(number(int_size)):
            function()
        take(number(int_size) * int_size)
        for _ in range(number(int_size)):
            text()
            take(2 * int_size)
        for _ in range(number(int_size)):
            text()
    function()
    return names


# The game's own names begin with a capital letter, apart from these.
LOWER_GLOBALS = set("assert error getmetatable ipairs math next pairs pcall print rawget rawset select setmetatable string "
                    "table tonumber tostring type unpack bit time date tinsert tContains wipe strtrim hooksecurefunc securecallfunction "
                    "coroutine debugprofilestop loadstring issecretvalue issecurevariable debugstack geterrorhandler".split())


def test_globals() -> None:
    """A misspelt or forgotten local becomes a global, to which the mocks would answer."""
    lua = lua51.LuaRuntime(encoding=None)
    dump = lua.eval(b"function(code) return string.dump(assert(loadstring(code))) end")
    for folder in ("Core", "Sources", "Routes", "UI"):
        for path in (ROOT / folder).glob("*.lua"):
            unknown = {name for name in global_names(dump(path.read_bytes())) if name[:1].islower()} - LOWER_GLOBALS
            assert not unknown, f"{path.name} uses the unknown globals {sorted(unknown)}"
    print("globals: ok")


def main() -> None:
    test_imports()
    test_globals()
    test_release_notes()
    test_logic()
    if len(sys.argv) < 2:
        return
    rxp = Path(sys.argv[1])
    cases: list[tuple[Any, ...]] = [
        (rxp, "Horde, Orc Warrior 12", HORDE,
         ["Horde-01-12_Durotar.lua", "Horde-12-22_Barrens.lua", "dungeon/Horde-12-22_Barrens.lua", *EXTRA]),
        (rxp, "Alliance, Human Mage 11", ALLIANCE,
         ["Alliance-1-13_Human.lua", "Alliance-11-20.lua", "dungeon/Alliance-11-20.lua", *EXTRA]),
    ]
    cases += [
        (rxp, "Walking paths, Horde", HORDE,
         ["Horde-01-12_Durotar.lua", "dungeon/Horde-12-22_Barrens.lua"], "walk_tests.lua"),
        (rxp, "Walking paths, Alliance", ALLIANCE,
         ["Alliance-1-13_Human.lua", "dungeon/Alliance-11-20.lua"], "walk_tests.lua"),
        (rxp, "Way ahead, size, settings", HORDE, ["Horde-01-12_Durotar.lua"], "trip_tests.lua", True),
        (rxp, "Far places, Horde", HORDE, ["Horde-01-12_Durotar.lua"], "travel_tests.lua", True),
        (rxp, "Far places, Alliance", ALLIANCE, ["Alliance-1-13_Human.lua"], "travel_tests.lua", True),
        (rxp, "Own routes, Horde", HORDE.replace("12", "17"),
         ["Horde-01-12_Durotar.lua", "Horde-12-22_Barrens.lua", "dungeon/Horde-12-22_Barrens.lua", *EXTRA],
         "route_tests.lua", True),
        (rxp, "Own routes, Alliance", ALLIANCE.replace("11", "18"),
         ["Alliance-1-13_Human.lua", "dungeon/Alliance-11-20.lua", *EXTRA], "route_tests.lua", True),
    ]
    cases += [
        (rxp, "DungeonJournal, Horde 58", HORDE.replace("12", "58"), ["Horde-01-12_Durotar.lua"], "journal_tests.lua", True),
        (rxp, "DungeonJournal, Alliance 20", ALLIANCE.replace("11", "20"), ["Alliance-1-13_Human.lua"], "journal_tests.lua", True),
        (rxp, "Quest items, Horde", HORDE, ["Horde-01-12_Durotar.lua"], "items_tests.lua", True),
        (rxp, "Quest items, Alliance", ALLIANCE, ["Alliance-11-20.lua"], "items_tests.lua", True),
        (rxp, "Group of two, Horde", HORDE.replace("12", "17"),
         ["Horde-01-12_Durotar.lua", "Horde-12-22_Barrens.lua", "dungeon/Horde-12-22_Barrens.lua", *EXTRA],
         "party_tests.lua", True),
        (rxp, "Ideal guide, Horde 17", HORDE.replace("12", "17"),
         ["Horde-01-12_Durotar.lua", "Horde-12-22_Barrens.lua", "dungeon/Horde-12-22_Barrens.lua", *EXTRA],
         "ideal_tests.lua", True),
        (rxp, "Ideal guide, Alliance 33", ALLIANCE.replace("11", "33"), ["Alliance-11-20.lua"], "ideal_tests.lua", True),
        (rxp, "Ideal guide, Alliance 1", ALLIANCE.replace("11", "1"),
         ["Alliance-1-13_Human.lua", "Alliance-1-10_NightElf.lua", "Alliance-11-20.lua"], "ideal_tests.lua", True),
    ]
    with ProcessPoolExecutor(max_workers=min(10, len(cases))) as pool:
        jobs = [pool.submit(test_restedxp, *case) for case in cases]
        if (rxp.parent / "QuestieDB").is_dir():
            jobs += [pool.submit(test_alone, rxp, "Without RestedXP, Horde 10", HORDE.replace("12", "10")),
                     pool.submit(test_alone, rxp, "Without RestedXP, Alliance 20", ALLIANCE.replace("11", "20"))]
            if (rxp.parent / "Polestar").is_dir():
                test_polestar_names(rxp.parent / "Polestar")
                jobs += [pool.submit(test_polestar, rxp, "Polestar and RestedXP, Horde 12", HORDE, "Horde",
                                     ["Horde-01-12_Durotar.lua"]),
                         pool.submit(test_polestar, rxp, "Polestar alone, Alliance 20", ALLIANCE.replace("11", "20"),
                                     "Alliance", [])]
        for job in jobs:
            job.result()
    print("\nall tests passed")


if __name__ == "__main__":
    main()
