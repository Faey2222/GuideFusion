local _, ns = ...

-- Knows where the character lies after it has died.
---@class GFCorpse
local Corpse = {}
ns.Corpse = Corpse

---@type table<number, number>  continent -> its map
local CONTINENT_MAPS = { [0] = 1415, [1] = 1414 }
-- Below this the game and the own memory mean the same place.
local SAME_PLACE_YARDS = 5

-- Where the character was last seen alive. Inside an instance that is its entrance, where the
-- way back leads to as well.
---@type GFPathPoint|nil
local lastAlive
---@type GFNode|nil
local node
local isGhost, isConfirmed = false, false

---@return boolean isDead
---@return boolean isReleased  the spirit walks
local function readState()
    if ns.Plain(UnitIsGhost("player")) then
        return true, true
    end
    -- A hunter who feigns death is alive.
    local feigns = UnitIsFeignDeath and ns.Plain(UnitIsFeignDeath("player"))
    return ns.Plain(UnitIsDead("player")) and not feigns or false, false
end

--- What the game says, for the zone or else for the whole continent.
---@param player GFPathPoint|nil
---@return GFPathPoint|nil
local function askGame(player)
    if not (C_DeathInfo and C_DeathInfo.GetCorpseMapPosition) then
        return nil
    end
    for _, map in ipairs({ ns.Plain(C_Map.GetBestMapForUnit("player")) or false, player and CONTINENT_MAPS[player.instance] or false }) do
        local place = map and C_DeathInfo.GetCorpseMapPosition(map)
        if place then
            local x, y = place:GetXY()
            x, y = ns.Plain(x), ns.Plain(y)
            if x and y and (x ~= 0 or y ~= 0) then
                local wx, wy, instance = ns.Geo.ToWorld(map --[[@as number]], x, y)
                if wx and wy and instance then
                    return { wx = wx, wy = wy, instance = instance }
                end
            end
        end
    end
    return nil
end

--- Where to go to live again, nil for the living. The same table as long as nothing changes.
---@param player GFPathPoint|nil
---@return GFNode|nil
function Corpse.Read(player)
    local isDead, isReleased = readState()
    local _, place = IsInInstance()
    if not isDead or place == "pvp" or place == "arena" then -- a battlefield revives by itself
        lastAlive = not isDead and player or lastAlive
        node, isGhost, isConfirmed = nil, false, false
        return nil
    end
    local new = not isConfirmed and isReleased and askGame(player) or nil
    isConfirmed = isConfirmed or new ~= nil
    local spot = new or node or lastAlive
    if not spot then
        return nil
    end
    local yards = node and ns.Journey.Distance(node, spot)
    if not node or isGhost ~= isReleased or not yards or yards > SAME_PLACE_YARDS then
        isGhost = isReleased
        node = {
            wx = spot.wx, wy = spot.wy, instance = spot.instance, mode = "walk", kind = "corpse", step = 0, chapter = 0,
            isReleased = isReleased,
        }
    end
    return node
end
