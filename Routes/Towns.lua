local _, ns = ...

local QuestData = ns.QuestData

-- Where the people of the other faction live, so that ways can keep away from them. Worked out
-- in the game from the installed QuestieDB, once for each of its versions. Nothing without it.
---@class GFTowns
local Towns = {}
ns.Towns = Towns

Towns.UNIT = 40 -- yards, unit of the stored places

local FORMAT = 1       -- raise it when the calculation changes
local LINK_YARDS = 55  -- people this close belong to the same place
local MIN_PEOPLE = 5   -- different ones; fewer are travellers or patrols
local MAX_SPAWNS = 12  -- those who are found everywhere say nothing about a town
local FRAME_MILLISECONDS = 4
local COMBAT_WAIT = 1  -- seconds

---@class GFTownPerson
---@field id number
---@field wx number
---@field wy number
---@field isKnown boolean|nil  already belongs to a place

---@alias GFTownPlaces table<number, string>  continent -> "x,y x,y ...", world position in units

---@type table<string, GFTownPlaces>  side -> places
local places = {}
---@type table<string, boolean>
local isBuilding = {}

---@param side "A"|"H"
---@param pause fun()
---@return table<number, GFTownPerson[]>  by continent
local function readPeople(side, pause)
    ---@type table<number, GFTownPerson[]>
    local people = {}
    for _, id in ipairs((QuestData.People())) do
        if QuestData.Get("Npc", id, "friendlyToFaction") == side then
            for area, points in pairs(QuestData.Get("Npc", id, "spawns") or {}) do
                local map = #points <= MAX_SPAWNS and QuestData.MapOf(area)
                for _, point in ipairs(map and points or {}) do
                    local spot = point[1] > 0 and ns.Geo.NewTarget(map, point[1] / 100, point[2] / 100, "")
                    if spot and spot.wx then
                        people[spot.instance] = people[spot.instance] or {}
                        table.insert(people[spot.instance], { id = id, wx = spot.wx, wy = spot.wy })
                    end
                end
            end
        end
        pause()
    end
    return people
end

---@param x number  square of the grid
---@param y number
---@return string
local function squareKey(x, y)
    return x .. "," .. y
end

--- Joins people who stand close together and notes where enough different ones do.
---@param people GFTownPerson[]
---@param pause fun()
---@return string
local function findPlaces(people, pause)
    ---@type table<string, GFTownPerson[]>
    local grid = {}
    for _, person in ipairs(people) do
        local key = squareKey(math.floor(person.wx / LINK_YARDS), math.floor(person.wy / LINK_YARDS))
        grid[key] = grid[key] or {}
        table.insert(grid[key], person)
    end
    ---@type string[]
    local result = {}
    ---@type table<string, boolean>
    local isNoted = {}
    for _, first in ipairs(people) do
        if not first.isKnown then
            first.isKnown = true
            local members, at = { first }, 1
            ---@type table<number, boolean>
            local ids = {}
            local different = 0
            while members[at] do
                local person = members[at]
                at = at + 1
                if not ids[person.id] then
                    ids[person.id], different = true, different + 1
                end
                local x, y = math.floor(person.wx / LINK_YARDS), math.floor(person.wy / LINK_YARDS)
                for dx = -1, 1 do
                    for dy = -1, 1 do
                        for _, other in ipairs(grid[squareKey(x + dx, y + dy)] or {}) do
                            local north, west = other.wx - person.wx, other.wy - person.wy
                            if not other.isKnown and north * north + west * west <= LINK_YARDS * LINK_YARDS then
                                other.isKnown = true
                                members[#members + 1] = other
                            end
                        end
                    end
                end
                pause()
            end
            for _, person in ipairs(different >= MIN_PEOPLE and members or {}) do
                local spot = squareKey(math.floor(person.wx / Towns.UNIT + 0.5), math.floor(person.wy / Towns.UNIT + 0.5))
                if not isNoted[spot] then
                    isNoted[spot] = true
                    result[#result + 1] = spot
                end
            end
        end
    end
    return table.concat(result, " ")
end

--- Belongs to the stored places: another QuestieDB may know other people.
---@return string
local function versionNow()
    return FORMAT .. ":" .. tostring(C_AddOns.GetAddOnMetadata("QuestieDB", "Version"))
end

---@param side "A"|"H"
local function build(side)
    isBuilding[side] = true
    local deadline = 0
    local worker = coroutine.create(function()
        local function pause()
            if debugprofilestop() > deadline then
                coroutine.yield()
            end
        end
        ---@type GFTownPlaces
        local found = {}
        for instance, people in pairs(readPeople(side, pause)) do
            local text = findPlaces(people, pause)
            found[instance] = text ~= "" and text or nil
        end
        return found
    end)
    local function resume()
        if InCombatLockdown() then
            C_Timer.After(COMBAT_WAIT, resume)
            return
        end
        deadline = debugprofilestop() + FRAME_MILLISECONDS
        local isOk, found = coroutine.resume(worker)
        if isOk and coroutine.status(worker) ~= "dead" then
            C_Timer.After(0, resume)
            return
        end
        isBuilding[side] = nil
        places[side] = isOk and found or {} -- after an error ways are planned without towns
        if not isOk then
            geterrorhandler()(found)
        elseif next(found) then
            GuideFusionDB.towns = GuideFusionDB.towns or {}
            GuideFusionDB.towns[side] = { version = versionNow(), places = found }
        end
    end
    C_Timer.After(0, resume)
end

--- The towns of a side. The first call for a version of QuestieDB starts the calculation.
---@param side "A"|"H"
---@return GFTownPlaces|nil  nil while they are still being worked out
function Towns.Of(side)
    if not places[side] and not isBuilding[side] then
        local stored = GuideFusionDB.towns and GuideFusionDB.towns[side]
        if not QuestData.IsAvailable() then
            places[side] = {}
        elseif stored and stored.version == versionNow() then
            places[side] = stored.places
        else
            build(side)
        end
    end
    return places[side]
end
