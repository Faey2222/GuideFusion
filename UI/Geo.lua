local _, ns = ...

-- Map geometry.
---@class GFGeo
local Geo = {}
ns.Geo = Geo

local COSMIC, WORLD, CONTINENT = Enum.UIMapType.Cosmic, Enum.UIMapType.World, Enum.UIMapType.Continent
local AZEROTH_MAP = 947

local hbd = ns.World.Library

---@type table<number, number>
local instanceByMap = {}
---@type table<number, number>
local continentByMap = {}

---@param map number
---@return number|nil
local function instanceOf(map)
    if instanceByMap[map] == nil then
        local lib = hbd()
        if lib then
            local _, _, instance = lib:GetWorldCoordinatesFromZone(0.5, 0.5, map)
            instanceByMap[map] = instance
        end
    end
    return instanceByMap[map]
end

---@param map number
---@return string
function Geo.MapName(map)
    local info = C_Map.GetMapInfo(map)
    return info and info.name or tostring(map)
end

---@param map number
---@return number|nil
function Geo.ContinentOf(map)
    if continentByMap[map] then
        return continentByMap[map]
    end
    local current = map
    for _ = 1, 8 do
        local info = C_Map.GetMapInfo(current)
        if not info or info.mapType == COSMIC or info.mapType == WORLD then
            return nil
        end
        if info.mapType == CONTINENT then
            continentByMap[map] = current
            return current
        end
        current = info.parentMapID
    end
    return nil
end

---@return number
function Geo.WorldMap()
    return AZEROTH_MAP
end

--- Some guide points use continent coordinates. Resolve them to their zone.
---@param map number
---@param x number
---@param y number
---@return number map
---@return number x
---@return number y
function Geo.ToZone(map, x, y)
    local info = C_Map.GetMapInfo(map)
    if not info or info.mapType ~= CONTINENT then
        return map, x, y
    end
    local zone = C_Map.GetMapInfoAtPosition(map, x, y)
    local lib = hbd()
    if not zone or zone.mapID == map or not lib then
        return map, x, y
    end
    local wx, wy = lib:GetWorldCoordinatesFromZone(x, y, map)
    if not wx then
        return map, x, y
    end
    local zx, zy = lib:GetZoneCoordinatesFromWorld(wx, wy, zone.mapID, true)
    if not zx then
        return map, x, y
    end
    return zone.mapID, zx, zy
end

---@param map number
---@param x number  0..1
---@param y number  0..1
---@return number|nil wx
---@return number|nil wy
---@return number|nil instance
function Geo.ToWorld(map, x, y)
    local lib = hbd()
    if not lib then
        return nil, nil, nil
    end
    return lib:GetWorldCoordinatesFromZone(x, y, map)
end

--- A place the player wants to go to.
---@param map number
---@param x number  0..1
---@param y number  0..1
---@param title string
---@param text string|nil
---@return GFNode
function Geo.NewTarget(map, x, y, title, text)
    map, x, y = Geo.ToZone(map, x, y)
    local lib = hbd()
    local wx, wy, instance
    if lib then
        wx, wy, instance = lib:GetWorldCoordinatesFromZone(x, y, map)
    end
    return {
        map = map, x = x, y = y, wx = wx, wy = wy, instance = instance,
        mode = "walk", kind = "target", step = 0, chapter = 0, title = title, text = text,
    }
end

--- Position of a node on any map; may lie outside 0..1.
---@param node GFNode|GFPathPoint
---@param map number
---@return number|nil x
---@return number|nil y
function Geo.Project(node, map)
    if node.map == map and node.x then
        return node.x, node.y
    end
    local lib = hbd()
    if not (lib and node.wx and node.wy and node.instance) then
        return nil, nil
    end
    if map == AZEROTH_MAP then
        return lib:GetAzerothWorldMapCoordinatesFromWorld(node.wx, node.wy, node.instance, true)
    end
    if instanceOf(map) ~= node.instance then
        return nil, nil
    end
    return lib:GetZoneCoordinatesFromWorld(node.wx, node.wy, map, true)
end
