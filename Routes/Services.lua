local _, ns = ...

local QuestData = ns.QuestData

-- Finds the nearest innkeeper, flight master and so on, from QuestieDB's list of people.
---@class GFServices
local Services = {}
ns.Services = Services

---@alias GFService "flight"|"inn"|"repair"|"vendor"|"trainer"|"stable"|"bank"|"auction"|"spirit"

---@type { key: GFService, flag: string }[]
local SERVICES = {
    { key = "flight", flag = "FLIGHT_MASTER" }, { key = "inn", flag = "INNKEEPER" },
    { key = "repair", flag = "REPAIR" }, { key = "vendor", flag = "VENDOR" }, { key = "trainer", flag = "TRAINER" },
    { key = "stable", flag = "STABLEMASTER" }, { key = "bank", flag = "BANKER" },
    { key = "auction", flag = "AUCTIONEER" }, { key = "spirit", flag = "SPIRIT_HEALER" },
}
local FRAME_MILLISECONDS = 3

---@class GFServicePerson
---@field id number
---@field name string
---@field title string
---@field nodes GFNode[]

---@type table<GFService, GFServicePerson[]>|nil
local index
local isIndexing = false
---@type fun()[]
local waiting = {}

--- What this character can use.
---@return GFService[]
function Services.List()
    ---@type GFService[]
    local keys = {}
    local _, class = UnitClass("player")
    for _, service in ipairs(SERVICES) do
        if service.key ~= "stable" or class == "HUNTER" then
            keys[#keys + 1] = service.key
        end
    end
    return keys
end

---@param title string|nil
---@return boolean
local function trainsPlayer(title)
    local name, token = UnitClass("player")
    local known = LOCALIZED_CLASS_NAMES_MALE and LOCALIZED_CLASS_NAMES_MALE[token] or name
    title = (title or ""):lower()
    return title:find(tostring(known):lower(), 1, true) ~= nil or title:find(token:lower(), 1, true) ~= nil
end

--- All places of a person.
---@param id number
---@param name string
---@param title string|nil
---@return GFNode[]
local function nodesOf(id, name, title)
    ---@type GFNode[]
    local nodes = {}
    for area, points in pairs(QuestData.Get("Npc", id, "spawns") or {}) do
        local map = QuestData.MapOf(area)
        for _, point in ipairs(map and points or {}) do
            if point[1] >= 0 then
                nodes[#nodes + 1] = ns.Geo.NewTarget(map, point[1] / 100, point[2] / 100, name, title)
            end
        end
    end
    return nodes
end

---@param result table<GFService, GFServicePerson[]>
---@param id number
---@param flags table<string, number>
---@param side string
local function sortIn(result, id, flags, side)
    local mask = QuestData.Get("Npc", id, "npcFlags")
    if not mask or mask <= 1 then
        return
    end
    local friendly = QuestData.Get("Npc", id, "friendlyToFaction")
    local title = QuestData.Get("Npc", id, "subName")
    ---@type GFServicePerson|nil
    local person
    for _, service in ipairs(SERVICES) do
        local flag = flags[service.flag]
        local fits = flag and math.floor(mask / flag) % 2 == 1
            -- Spirit healers belong to nobody.
            and (service.key == "spirit" or friendly and friendly:find(side, 1, true))
            and (service.key ~= "trainer" or trainsPlayer(title))
        if fits then
            local name = QuestData.Get("Npc", id, "name") or "?"
            person = person or { id = id, name = name, title = title or "", nodes = nodesOf(id, name, title) }
            table.insert(result[service.key], person)
        end
    end
end

--- Reads all people once, in small steps.
---@param onReady fun()
local function prepare(onReady)
    if index then
        onReady()
        return
    end
    waiting[#waiting + 1] = onReady
    if isIndexing then
        return
    end
    isIndexing = true
    local ids, flags = QuestData.People()
    local side = UnitFactionGroup("player") == "Horde" and "H" or "A"
    ---@type table<GFService, GFServicePerson[]>
    local result = {}
    for _, service in ipairs(SERVICES) do
        result[service.key] = {}
    end
    local position = 1
    local function step()
        local deadline = debugprofilestop() + FRAME_MILLISECONDS
        while debugprofilestop() < deadline do
            local id = ids[position]
            if not id then
                index, isIndexing = result, false
                local ready = waiting
                waiting = {}
                for _, callback in ipairs(ready) do
                    callback()
                end
                return
            end
            position = position + 1
            sortIn(result, id, flags, side)
        end
        C_Timer.After(0, step)
    end
    step()
end

--- All merchants around a place, each at the spot that is closest to it.
---@param place GFPathPoint|GFNode
---@param maxYards number
---@param onFound fun(merchants: GFMerchant[])
function Services.Near(place, maxYards, onFound)
    prepare(function()
        ---@type table<number, GFMerchant>
        local byId = {}
        ---@type GFMerchant[]
        local found = {}
        for _, key in ipairs({ "vendor", "repair" }) do
            for _, person in ipairs(index[key]) do
                local bestYards = maxYards
                for _, node in ipairs(person.nodes) do
                    local yards = ns.Journey.Distance(place, node)
                    if yards and yards <= bestYards then
                        bestYards = yards
                        if not byId[person.id] then
                            byId[person.id] = { id = person.id, node = node, repairs = false }
                            found[#found + 1] = byId[person.id]
                        end
                        byId[person.id].node = node
                        byId[person.id].repairs = byId[person.id].repairs or key == "repair"
                    end
                end
            end
        end
        onFound(found)
    end)
end

--- Nearest one on the character's continent.
---@param key GFService
---@param player GFPathPoint
---@param onFound fun(node: GFNode|nil)
function Services.Find(key, player, onFound)
    prepare(function()
        ---@type GFNode|nil
        local best
        local bestYards = math.huge
        for _, person in ipairs(index[key]) do
            for _, node in ipairs(person.nodes) do
                local yards = ns.Journey.Distance(player, node)
                if yards and yards < bestYards then
                    best, bestYards = node, yards
                end
            end
        end
        onFound(best)
    end)
end
