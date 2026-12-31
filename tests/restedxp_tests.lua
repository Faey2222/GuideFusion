local source = GF.Sources.Get("restedxp")
assert(source.IsAvailable(), "RestedXP interface not recognised")
print("parser errors reported by RestedXP itself: " .. #RXPNS.errorLog .. (RXPNS.errorLog[1] and ("  e.g. " .. tostring(RXPNS.errorLog[1]):sub(1, 140):gsub("\n", " ")) or ""))

local refs = source.GetGuides()
assert(#refs > 0, "no guides listed")
print("guides listed: " .. #refs)

-- a guide that includes a missing one: RestedXP tells the chat, but not while GuideFusion only reads
do
    local ref, comms, told = refs[1], RXPNS.comms, 0
    local guide, say = RXPNS:FetchGuide(ref.handle.group, ref.handle.name), comms.PrettyPrint
    local function count() told = told + 1 end
    comms.PrettyPrint = count
    guide.steps[1].include = "Missing\\\\Guide"
    RXPNS.ProcessGuideTable(guide) assert(told > 0, "RestedXP does not complain any more")
    told = 0 assert(source.ReadChapter(ref)) assert(told == 0, "reading writes to the chat")
    assert(comms.PrettyPrint == count, "RestedXP stays silent")
    guide.steps[1].include, comms.PrettyPrint = nil, say
end

-- the hidden arrow does not tell the chat that its goal is on another continent; everything else is still told
do
    local arrow, comms, said, tell = RXPNS.arrowFrame, RXPNS.comms, {}, print
    local text, getText, wrong, path, area = arrow.text, arrow.text.GetText, arrow.wrongContinent, ERR_TAXINOSUCHPATH, SPELL_FAILED_INCORRECT_AREA
    ERR_TAXINOSUCHPATH, SPELL_FAILED_INCORRECT_AREA = "No path!", "Wrong zone."
    local function draw(isArrowVisible)
        source.SetVisible(false, isArrowVisible, false, false, false)
        said, arrow.wrongContinent = {}, true
        text.GetText = function() return "" end
        print = function(line) said[#said + 1] = line end
        RXPNS.DrawArrow(arrow) comms.PrettyPrint("Else %s", "told") comms.PrettyPrint("Plain")
        print = tell
        return #said
    end
    assert(draw(true) == 3, "RestedXP's arrow does not complain any more")
    assert(draw(false) == 2, "the hidden arrow writes to the chat")
    assert(draw(true) == 3, "RestedXP stays silent")
    source.SetVisible(false, false, false, false, false)
    text.GetText, arrow.wrongContinent, ERR_TAXINOSUCHPATH, SPELL_FAILED_INCORRECT_AREA = getText, wrong, path, area
end

-- a step that flies never picks the goal by itself, but still notices that a flight was taken
do
    local taken, finished, done = 0, 0, RXPNS.SetElementComplete
    local names = { "TakeTaxiNode", "NumTaxiNodes", "UnitPosition", "UnitOnTaxi", "IsShiftKeyDown", "getglobal" } local kept = {}
    for _, name in ipairs(names) do kept[name] = _G[name] or false end
    TakeTaxiNode, NumTaxiNodes = function() taken = taken + 1 end, function() return 1 end
    UnitPosition, UnitOnTaxi, IsShiftKeyDown, getglobal = function() return 0, 0, 0, 1 end, function() return true end, function() return false end, function() end
    local info, points, update = RXPNS.flightInfo, RXPNS.FPDB, RXPNS.TAXIMAP_OPENED
    local automatic = RXPNS.settings.profile.enableFPAutomation
    RXPNS.settings.profile.enableFPAutomation = true
    RXPNS.flightInfo, RXPNS.FPDB, RXPNS.TAXIMAP_OPENED = { [1] = 7, startFlight = 0 }, { [RXPNS.player.faction] = { [7] = { name = "Ratchet" } } }, function() end
    RXPNS.SetElementComplete = function() finished = finished + 1 end
    local frame = { element = { tag = "fly", location = "RATCHET", step = { active = true } } }
    local fly, original = RXPNS.functions.fly, nil
    for i = 1, 4 do local name, up = debug.getupvalue(fly, i) if name == "fly" then original = up end end
    assert(original, "RestedXP is not guarded")(frame, "TAXIMAP_OPENED") assert(taken == 1, "RestedXP flies in another way")
    fly(frame, "TAXIMAP_OPENED") assert(taken == 1, "took off by itself")
    fly(frame, "ZONE_CHANGED") assert(finished == 1 and taken == 1, "the step does not notice the flight")
    assert(fly("fly", "Fly to Ratchet", "Ratchet").location == "RATCHET")
    RXPNS.flightInfo, RXPNS.FPDB, RXPNS.TAXIMAP_OPENED, RXPNS.SetElementComplete = info, points, update, done
    RXPNS.settings.profile.enableFPAutomation = automatic
    for name, value in pairs(kept) do _G[name] = value or nil end
end

-- a sentence that says nothing but whom to kill and what to loot, in any language
do
    local colors = RXPNS.guideTextColors RXPNS.guideTextColors = { RXP_ENEMY_ = "FFFF5722", RXP_LOOT_ = "FF00BCD4" }
    local read = GF.RestedXP.ReadOrder local function enemy(n) return "|c" .. RXPNS.guideTextColors.RXP_ENEMY_ .. n .. "|r" end local function loot(n) return "|c" .. RXPNS.guideTextColors.RXP_LOOT_ .. n .. "|r" end
    local foes, items = read("T\195\182tet " .. enemy("Rex") .. " und " .. enemy("Alter Rex") .. ". Pl\195\188ndert sie f\195\188r " .. loot("Knochen") .. " und " .. loot("Schuppe"), RXPNS)
    assert(foes and table.concat(foes, ",") == "Rex,Alter Rex" and table.concat(items, ",") == "Knochen,Schuppe")
    assert(read("Kill " .. enemy("Rex") .. ". Loot them for their " .. loot("Bones"), RXPNS) and read("Kill " .. enemy("Rex"), RXPNS))
    for _, more in ipairs({ "Kill " .. enemy("Rex") .. " in the cave", "Kill " .. enemy("Rex") .. ". Loot them for their " .. loot("Bones") .. " east of the river",
        "Open the chest", "Take " .. loot("Bones"), "Kill " .. enemy("Rex") .. " with |cFF123456the horn|r", "Kill " .. enemy("Rex") .. " |T1:0|t" }) do assert(not read(more, RXPNS), more) end
    RXPNS.guideTextColors = colors
end

local dungeonsFound = 0
for _, ref in ipairs(refs) do
    RXPNS.currentGuideName = "UNTOUCHED"
    local chapter, err = source.ReadChapter(ref)
    assert(chapter, err)
    assert(RXPNS.currentGuideName == "UNTOUCHED", "preview changed the active guide")
    local journey = GF.Journey.Build({ chapter }, GF.Geo.MapName)
    local names, modes = {}, {}
    for _, station in ipairs(journey.stations) do
        if station.kind == "dungeon" then names[#names + 1] = station.title end
    end
    for _, n in ipairs(journey.nodes) do
        assert(n.x == n.x and n.map and GF.Theme.modes[n.mode] and GF.Theme.kinds[n.kind])
        if n.mode ~= "walk" then modes[n.mode] = (modes[n.mode] or 0) + 1 end
    end
    dungeonsFound = dungeonsFound + #names
    local travel = {}
    for mode, count in pairs(modes) do travel[#travel + 1] = mode .. "=" .. count end
    table.sort(travel)
    print(("  %-34s nodes %4d stations %3d  %s  %s"):format(ref.handle.name:sub(1, 34), #journey.nodes,
        #journey.stations, table.concat(travel, " "), #names > 0 and ("DUNGEON " .. table.concat(names, ", ")) or ""))
end
assert(dungeonsFound > 0, "no dungeon recognised")

-- click through the real window
GuideFusion_Toggle()
RunTimers()
local window = GF.MainWindow
assert(window.frame:IsShown())
local start
for _, ref in ipairs(refs) do
    if ref.group:find("Forever Dungeon Guide") and source.GetNext(ref) then start = ref break end
end
assert(start, "no chapter chain found")
window.scopeTabs.buttons.journey:Click()
window:Open(start)
RunTimers()
assert(window.journey and #window.journey.chapters > 1, "chain not followed")
print(("journey from '%s': %d chapters, %d nodes, %d stations, %.0f s"):format(start.handle.name,
    #window.journey.chapters, #window.journey.nodes, #window.journey.stations, window.journey.duration))

-- Zones with real bounds in the mock: a route there must be visible.
local known, knownNode = { [1411] = true, [1413] = true, [1429] = true, [1436] = true }, nil
for i, n in ipairs(window.journey.nodes) do
    if known[n.map] and known[window.journey.stations[GF.Journey.StationAt(window.journey, i)].map] then
        knownNode = i
        break
    end
end
assert(knownNode, "journey never visits a zone with known bounds")

for _, view in ipairs({ "zone", "continent", "world" }) do
    window.viewTabs.buttons[view]:Click()
    window:SeekToNode(knownNode)
    local firstLines, firstMap = window.canvas.drawnCount, window.canvas.map
    assert(firstLines > 0, "no route drawn in " .. window.canvas.view)
    window.playButton:Click()
    assert(window.isPlaying)
    local frames = 0
    while window.isPlaying do
        window.frame.scripts.OnUpdate(window.frame, 0.25)
        frames = frames + 1
        assert(frames < 100000)
    end
    print(("  view %-9s map %s lines %d"):format(window.canvas.view, tostring(firstMap), firstLines))
    window:Seek(0)
end
for i = 1, #window.journey.stations do window:SeekToNode(window.journey.stations[i].first) end
window.modeTabs.buttons.guides:Click()
RunTimers()
assert(window.mode == "guides" and #window.list.rows > 0)

-- guides are split by dungeons once the background scan is done
assert(#GF.DungeonIndex.Pending(refs) == 0, "scan incomplete")
local split = {}
for _, group in ipairs(GF.DungeonIndex.Groups(source.GetGuides())) do
    split[group.name] = group.hasDungeons
    print(("  %-40s %s"):format(group.name, group.hasDungeons and "WITH dungeons" or "without"))
end
local side = PLAYER.faction == "Horde" and "(H)" or "(A)"
assert(split["RestedXP Forever Dungeon Guide " .. side] == true)
assert(split["RestedXP Forever Guide " .. side] == false)
assert(split["RestedXP Endgame Guides"] == true)
-- the dungeon overview lists the same guides from the other side
window.modeTabs.buttons.dungeons:Click()
assert(window.mode == "dungeons" and #window.list.rows > 0)
for _, entry in ipairs(GF.DungeonIndex.Dungeons(refs)) do
    assert(#entry.visitedBy + #entry.optionalIn > 0)
    for _, ref in ipairs(entry.visitedBy) do
        assert(table.concat(GF.DungeonIndex.Get(ref).visited, ","):find(entry.name, 1, true))
    end
end
assert(#window.side.rows == #GF.DungeonIndex.Dungeons(refs) and window.detail.frame:IsShown())
for i, row in ipairs(window.side.rows) do
    row.onClick()
    assert(window.dungeon == row.text and window.side.rows[i].isSelected and window.pageTitle.text == row.text and #window.list.rows > 1)
end
window.modeTabs.buttons.guides:Click()
-- results survive a reload, a changed dungeon selection is checked again
RXPNS.settings.profile.dungeons.RFC = true
assert(#GF.DungeonIndex.Pending(source.GetGuides()) == #refs)
RXPNS.settings.profile.dungeons.RFC = nil
assert(#GF.DungeonIndex.Pending(source.GetGuides()) == 0)

-- a newer load cancels the older one
local calls = 0
GF.Sources.LoadChapters(refs[1], false, function() end, function() calls = calls + 100 end)
GF.Sources.LoadChapters(refs[2], false, function() end, function() calls = calls + 1 end)
RunTimers()
assert(calls == 1)

-- activation uses RestedXP's own loader and respects combat
local loaded
RXPNS.LoadGuide = function(_, guide) loaded = guide RXPNS.currentGuide = guide end
MOCK_COMBAT = true
assert(source.Activate(start) == false and not loaded)
MOCK_COMBAT = false
window:Open(start)
RunTimers()
window.startButton:Click()
assert(loaded and window:IsActiveRef())
print("window, chain, playback, cancel, activation: ok")

-- texts of the step window: own signs in front, icons as high as letters, advice apart from tasks
do
    local rxp = RXPNS or RXP or _G.RXPGuides
    local source = GF.Sources.Get("restedxp")
    local steps, talks, hints, tasks = source.GetStepList(), 0, 0, 0
    for _, index in ipairs(steps) do
        local text = source.GetStepText(index)
        assert(not text:find("chatbubble") and not text:find("|T[^|:]+:%d+|t"), "icon of a foreign size: " .. text)
        if text:find("Media\\talk", 1, true) then talks = talks + 1 end
        if text:lower():find("|cffcdbb82", 1, true) then hints = hints + 1 end
    end
    assert(talks > 0 and hints > 0, "no signs or advice found")
end
