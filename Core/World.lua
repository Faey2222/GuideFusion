local _, ns = ...

-- Converts between map and world coordinates. The library HereBeDragons does this when another
-- addon brings it along, otherwise the client's own functions. World axes: x west, y north.
---@class GFWorld
local World = {}
ns.World = World

local AZEROTH_MAP = 947
---@type table<number, number>  continent -> its map
local CONTINENT_MAPS = { [0] = 1415, [1] = 1414 }

---@class GFMapBounds
---@field west number
---@field north number
---@field width number
---@field height number
---@field instance number

---@type table<number, GFMapBounds|false>
local bounds = {}
---@type table<number, { left: number, top: number, width: number, height: number }|false>
local continentRects = {}

--- Edges of a map. Its corner and its middle are enough, the scale is the same everywhere.
---@param map number
---@return GFMapBounds|nil
local function boundsOf(map)
    if bounds[map] == nil then
        bounds[map] = false
        local instance, corner = C_Map.GetWorldPosFromMapPos(map, CreateVector2D(0, 0))
        local _, middle = C_Map.GetWorldPosFromMapPos(map, CreateVector2D(0.5, 0.5))
        if instance and corner and middle then
            local north, west = corner:GetXY()
            local middleNorth, middleWest = middle:GetXY()
            local width, height = (west - middleWest) * 2, (north - middleNorth) * 2
            if width > 0 and height > 0 then
                bounds[map] = { west = west, north = north, width = width, height = height, instance = instance }
            end
        end
    end
    return bounds[map] or nil
end

--- Where a continent lies on the map of the world.
---@param instance number
---@return { left: number, top: number, width: number, height: number }|nil
local function continentRect(instance)
    if continentRects[instance] == nil then
        continentRects[instance] = false
        local map = CONTINENT_MAPS[instance]
        if map then
            local left, right, top, bottom = C_Map.GetMapRectOnMap(map, AZEROTH_MAP)
            if left and right > left and bottom > top then
                continentRects[instance] = { left = left, top = top, width = right - left, height = bottom - top }
            end
        end
    end
    return continentRects[instance] or nil
end

-- The part of HereBeDragons that GuideFusion uses, with the same names and results.
local own = {}

function own:GetWorldCoordinatesFromZone(x, y, map)
    local area = boundsOf(map)
    if not area then
        return nil, nil, nil
    end
    return area.west - x * area.width, area.north - y * area.height, area.instance
end

function own:GetZoneCoordinatesFromWorld(wx, wy, map)
    local area = boundsOf(map)
    if not area then
        return nil, nil
    end
    return (area.west - wx) / area.width, (area.north - wy) / area.height
end

function own:GetAzerothWorldMapCoordinatesFromWorld(wx, wy, instance)
    local rect = continentRect(instance)
    local x, y
    if rect then
        x, y = own:GetZoneCoordinatesFromWorld(wx, wy, CONTINENT_MAPS[instance])
    end
    if not (rect and x) then
        return nil, nil
    end
    return rect.left + x * rect.width, rect.top + y * rect.height
end

function own:GetUnitWorldPosition(unit)
    local north, west, _, instance = UnitPosition(unit)
    return west, north, instance
end

function own:GetPlayerWorldPosition()
    return own:GetUnitWorldPosition("player")
end

---@return table
function World.Library()
    return LibStub and LibStub("HereBeDragons-2.0", true) or own
end

World.own = own -- for tests
