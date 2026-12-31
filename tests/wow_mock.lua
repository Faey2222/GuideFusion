-- Minimal stand-in for the WoW client. Unknown API calls return an inert object,
-- so real addon code can be loaded without listing every function it touches.
local inert = {}
local function returnsInert() return inert end
setmetatable(inert, {
    __index = function(_, key)
        if type(key) == "number" then return nil end
        return inert
    end,
    __newindex = function() end,
    __call = returnsInert,
    __add = function() return 0 end, __sub = function() return 0 end,
    __mul = function() return 0 end, __div = function() return 0 end,
    __unm = function() return 0 end, __mod = function() return 0 end,
    __lt = function() return false end, __le = function() return false end,
    __concat = function(a, b)
        return (type(a) == "string" and a or "") .. (type(b) == "string" and b or "")
    end,
})
MOCK_INERT = inert

function strsplit(sep, text)
    local parts = {}
    for part in (text .. sep):gmatch("(.-)" .. sep:gsub("%p", "%%%0")) do parts[#parts + 1] = part end
    return unpack(parts)
end
function strtrim(s) return (s:gsub("^%s+", ""):gsub("%s+$", "")) end
strupper, strlower, strmatch, strfind, strsub, strbyte, strchar, strlen, gsub, gmatch, format =
    string.upper, string.lower, string.match, string.find, string.sub, string.byte, string.char,
    string.len, string.gsub, string.gmatch, string.format
tinsert, tremove, sort, floor, ceil, min, max, abs, mod =
    table.insert, table.remove, table.sort, math.floor, math.ceil, math.min, math.max, math.abs, math.fmod
function wipe(t) for k in pairs(t) do t[k] = nil end return t end
table.wipe = wipe
function CopyTable(t, shallow)
    local copy = {}
    for k, v in pairs(t) do copy[k] = (type(v) == "table" and not shallow) and CopyTable(v) or v end
    return copy
end
function tContains(t, v) for _, x in pairs(t) do if x == v then return true end end return false end
function debugprofilestop() return 0 end
function GetTime() return 0 end
function time() return 0 end
date = os.date
function hooksecurefunc() end
function securecallfunction(f, ...) return f(...) end
function geterrorhandler() return function(e) error(e, 0) end end

bit = {}
local function bitop(a, b, test)
    local result, place = 0, 1
    a, b = a % 2 ^ 32, b % 2 ^ 32
    while a > 0 or b > 0 do
        if test(a % 2, b % 2) then result = result + place end
        a, b, place = math.floor(a / 2), math.floor(b / 2), place * 2
    end
    return result
end
function bit.band(a, b) return bitop(a, b, function(x, y) return x == 1 and y == 1 end) end
function bit.bor(a, b) return bitop(a, b, function(x, y) return x == 1 or y == 1 end) end
function bit.bxor(a, b) return bitop(a, b, function(x, y) return x ~= y end) end
function bit.lshift(a, n) return (a * 2 ^ n) % 2 ^ 32 end
function bit.rshift(a, n) return math.floor(a % 2 ^ 32 / 2 ^ n) end

-- Character under test, set by the runner through PLAYER.
PLAYER = PLAYER or { faction = "Horde", race = "Orc", class = "WARRIOR", level = 12 }
function GetLocale() return "enUS" end
function GetBuildInfo() return "1.60.1", "1", "", 16001 end
function UnitFactionGroup() return PLAYER.faction, PLAYER.faction end
function UnitRace() return PLAYER.race, PLAYER.race, ({ Human = 1, Orc = 2 })[PLAYER.race] end
function UnitClass() return PLAYER.class, PLAYER.class, ({ WARRIOR = 1, MAGE = 8 })[PLAYER.class] end
function UnitOnTaxi() return MOCK_TAXI == true end
function UnitLevel() return PLAYER.level end
function UnitName() return "Test", "Player" end
function UnitGUID() return "Player-1-1" end
function UnitSex() return 2 end
function GetRealmName() return "Test" end
function GetCurrentRegion() return 3 end
function InCombatLockdown() return MOCK_COMBAT == true end
function UnitIsDead() return MOCK_DEAD == "body" or MOCK_DEAD == "feigned" end
function UnitIsGhost() return MOCK_DEAD == "ghost" end
function UnitIsFeignDeath() return MOCK_DEAD == "feigned" end
C_DeathInfo = { GetCorpseMapPosition = function() end }
function GetCVar() return "0" end
C_AddOns = setmetatable({ GetAddOnMetadata = function() return "4.0.0" end }, { __index = returnsInert })
function IsShiftKeyDown() return false end

Enum = setmetatable({ UIMapType = { Cosmic = 0, World = 1, Continent = 2, Zone = 3, Dungeon = 4 } },
    { __index = returnsInert })

-- Real bounds (left, top, width, height) for the zones the tests look at closely,
-- a coarse grid for all others.
local BOUNDS = {
    [1411] = { -1962.5, 1808.3, 5287.5, 3525 }, [1413] = { 2622.9, 1612.5, 10133.3, 6756.25 },
    [1429] = { 1535.4, -7939.6, 3470.8, 2314.6 }, [1436] = { 3016.7, -9400, 3500, 2333.3 },
}
local CONTINENTS = { [1414] = 1, [1415] = 0 }
local KALIMDOR = {}
for _, id in ipairs({ 1411, 1412, 1413, 1438, 1439, 1440, 1441, 1442, 1443, 1444, 1445, 1446, 1447,
    1448, 1449, 1450, 1451, 1452, 1454, 1456, 1457 }) do KALIMDOR[id] = true end
local AREAS = { [2437] = "Ragefire Chasm", [1581] = "The Deadmines", [718] = "Wailing Caverns",
    [16611] = "Ruins of Lordaeron", [153] = "Ruins of Lordaeron", [16919] = "Hall of Thanes",
    [1584] = "Blackrock Depths", [1583] = "Blackrock Spire", [2017] = "Stratholme", [2057] = "Scholomance",
    [2557] = "Dire Maul" }
local function rect(map)
    if CONTINENTS[map] then return 20000, 20000, 40000, 40000, CONTINENTS[map] end
    local real = REAL_BOUNDS and REAL_BOUNDS[map]
    if real then return real[1], real[2], real[3], real[4], real[5] end
    local bounds = BOUNDS[map]
    if bounds then return bounds[1], bounds[2], bounds[3], bounds[4], KALIMDOR[map] and 1 or 0 end
    local slot = map % 1411
    local column, row = slot % 7, math.floor(slot / 7) % 8
    return 17500 - column * 5000, 13200 - row * 3300, 5000, 3300, KALIMDOR[map] and 1 or 0
end
C_Map = setmetatable({
    GetMapInfo = function(map)
        if type(map) ~= "number" then return nil end
        if map == 947 then return { mapID = 947, name = "Azeroth", mapType = 1, parentMapID = 946 } end
        if map == 291 then return { mapID = 291, name = "The Deadmines", mapType = 4, parentMapID = 1436 } end
        if CONTINENTS[map] then return { mapID = map, name = "Continent " .. map, mapType = 2, parentMapID = 947 } end
        return { mapID = map, name = "Zone " .. map, mapType = 3, parentMapID = KALIMDOR[map] and 1414 or 1415 }
    end,
    GetMapInfoAtPosition = function(map) return C_Map.GetMapInfo(map == 1414 and 1413 or 1436) end,
    GetAreaInfo = function(id) return AREAS[id] or ("Area " .. tostring(id)) end,
    GetBestMapForUnit = function() return 1411 end,
    GetMapArtLayers = function() return { { layerWidth = 1002, layerHeight = 668, tileWidth = 256, tileHeight = 256 } } end,
    GetMapArtLayerTextures = function() local t = {} for i = 1, 12 do t[i] = i end return t end,
}, { __index = returnsInert })

local HBD = setmetatable({}, { __index = returnsInert })
function HBD:GetWorldCoordinatesFromZone(x, y, map)
    local left, top, width, height, instance = rect(map)
    return left - x * width, top - y * height, instance
end
function HBD:GetZoneCoordinatesFromWorld(wx, wy, map)
    local left, top, width, height = rect(map)
    return (left - wx) / width, (top - wy) / height
end
function HBD:GetAzerothWorldMapCoordinatesFromWorld(wx, wy, instance)
    return (instance == 1 and 0.25 or 0.75) - wx / 100000, 0.5 - wy / 60000
end

HBD_REAL = HBD
-- The client's own functions, north before west
function CreateVector2D(x, y) return { x = x, y = y, GetXY = function(v) return v.x, v.y end } end
C_Map.GetWorldPosFromMapPos = function(map, point)
    local left, top, width, height, instance = rect(map)
    return instance, CreateVector2D(top - point.y * height, left - point.x * width)
end
C_Map.GetMapRectOnMap = function(map) if map == 1414 then return 0, 0.5, 0.1, 0.9 end return 0.5, 1, 0.1, 0.9 end

-- Library stubs
local libs = { ["HereBeDragons-2.0"] = HBD }
MESSAGES = {}
libs["AceEvent-3.0"] = { Embed = function(_, target)
    function target:RegisterMessage(name, callback) MESSAGES[name] = callback end
    return target
end }
libs["AceAddon-3.0"] = { NewAddon = function(_, target)
    function target:NewModule(_, module) return type(module) == "table" and module or setmetatable({}, { __index = returnsInert }) end
    for _, name in ipairs({ "RegisterMessage", "UnregisterMessage", "SendMessage", "RegisterEvent", "UnregisterEvent" }) do
        target[name] = target[name] or function() end
    end
    return target
end }
libs["AceLocale-3.0"] = { GetLocale = function()
    return setmetatable({}, { __index = function(_, key) return key end, __call = function(_, key) return key end })
end, NewLocale = function() return nil end }
LibStub = setmetatable({ GetLibrary = function(_, name) return libs[name] or inert end },
    { __call = function(_, name) return libs[name] or inert end })

TIMERS = {}
C_Timer = { After = function(_, callback) TIMERS[#TIMERS + 1] = callback end, NewTicker = returnsInert, NewTimer = returnsInert }
function RunTimers()
    while #TIMERS > 0 do table.remove(TIMERS, 1)() end
end
UISpecialFrames, SlashCmdList = {}, {}
