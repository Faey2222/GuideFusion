local addonName, ns = ...

-- Facts about quests: level, prerequisites, places. They come from the separate addon
-- QuestieDB if it is installed. Everything here answers nil without it.
---@class GFQuestData
local QuestData = {}
ns.QuestData = QuestData

local CONTRACT = 7
local INDEX_STEP = 300
local MAX_RESULTS = 60
-- Spawns closer than this belong to the same place (percent of the zone map).
local CLUSTER = 6
-- What more kinds of enemies drop than this is found everywhere, their places say nothing.
local MAX_SOURCES = 6

-- Dungeons of the levelling years: QuestieDB area -> RestedXP's short name.
---@type table<number, string>
local DUNGEONS = {
    [2437] = "RFC", [1581] = "DM", [718] = "WC", [209] = "SFK", [719] = "BFD", [717] = "STOCKS",
    [721] = "GNOMER", [491] = "RFK", [796] = "SM", [722] = "RFD", [1337] = "ULDA", [1176] = "ZF",
    [2100] = "MARA", [1477] = "ST", [1584] = "BRD", [1583] = "LBRS", [2557] = "DME",
    [2057] = "SCHOLO", [2017] = "STRAT",
}

---@class GFPlace
---@field name string
---@field map number|nil   uiMapID, nil if the place is unknown or inside an instance
---@field x number|nil     percent
---@field y number|nil     percent
---@field isNpc boolean
---@field isOnly boolean|nil  there is no other place for it

---@class GFObjectiveInfo
---@field kind "kill"|"object"|"item"|"event"
---@field name string|nil
---@field place GFPlace|nil
---@field item number|nil
---@field sources { [1]: "Npc"|"Object", [2]: number }[]|nil  who or what has to be found

---@class GFSpot: GFPathPoint
---@field zone number  uiMapID
---@field x number     percent
---@field y number     percent
---@field seen number|nil  when the character was there last

---@class GFInstance
---@field area number
---@field tag string
---@field name string
---@field map number
---@field x number
---@field y number
---@field quests number[]
---@field level number  middle level of its quests

local library
local hasLooked = false

---@return table|nil
local function lib()
    if not hasLooked then
        hasLooked = true
        if type(GetLibQuestieDB) == "function" then
            local ok, result = pcall(GetLibQuestieDB, CONTRACT, addonName)
            library = ok and result or nil
        end
    end
    return library
end

---@return boolean
function QuestData.IsAvailable()
    return lib() ~= nil
end

---@param entity "Quest"|"Npc"|"Object"|"Item"
---@param id number
---@param field string
---@return any
local function get(entity, id, field)
    local source = lib()
    if not source then
        return nil
    end
    local ok, value = pcall(source[entity].Get, id, field)
    return ok and value or nil
end

QuestData.Get = get

--- Direct access for whoever goes through all entries.
---@param entity "Npc"|"Item"|"Object"
---@return table|nil  Get, GetRaw (always English), GetAllIds
function QuestData.Reader(entity)
    local source = lib()
    local read = source and source[entity]
    return read and read.GetRaw and read.GetAllIds and read or nil
end

--- A whole table of reference data.
---@param name string
---@return table|nil
function QuestData.Support(name)
    local source = lib()
    return source and source.Support and source.Support.Get(name) or nil
end

---@return number[]
function QuestData.AllIds()
    return lib() and lib().Quest.GetAllIds() or {}
end

--- All people with the meaning of their flags.
---@return number[] ids
---@return table<string, number> flags  name -> bit
function QuestData.People()
    local source = lib()
    local flags = source and source.Enum and source.Enum.npcFlags
    if not flags then
        return {}, {}
    end
    return source.Npc.GetAllIds(), flags
end

---@param id number
---@return boolean
function QuestData.Exists(id)
    return get("Quest", id, "name") ~= nil
end

---@param id number
---@return string|nil
function QuestData.Name(id)
    return get("Quest", id, "name")
end

---@param id number
---@return number|nil  nil if unknown or if the quest scales with the player
function QuestData.Level(id)
    local level = get("Quest", id, "questLevel")
    return level and level > 0 and level or nil
end

---@param id number
---@return number
function QuestData.RequiredLevel(id)
    return get("Quest", id, "requiredLevel") or 1
end

--- What has to be turned in first: one quest out of every group.
---@param id number
---@return number[][]
function QuestData.Prerequisites(id)
    ---@type number[][]
    local groups = {}
    local single = get("Quest", id, "preQuestSingle")
    if single and #single > 0 then
        groups[1] = single
    end
    for _, needed in ipairs(get("Quest", id, "preQuestGroup") or {}) do
        -- Negative means "accepted is enough". Turned in fulfils that as well.
        groups[#groups + 1] = { math.abs(needed) }
    end
    return groups
end

---@param mask number|nil
---@param index number|nil
---@return boolean
local function isInMask(mask, index)
    return not mask or mask == 0 or not index or math.floor(mask / 2 ^ (index - 1)) % 2 == 1
end

--- Whether a class and race may do a quest.
---@param id number
---@param class number|nil
---@param race number|nil
---@return boolean
function QuestData.Suits(id, class, race)
    return isInMask(get("Quest", id, "requiredClasses"), class) and isInMask(get("Quest", id, "requiredRaces"), race)
end

--- Whether the character may ever do this quest: race, class, faction.
---@param id number
---@return boolean
function QuestData.IsForPlayer(id)
    local _, _, class = UnitClass("player")
    local _, _, race = UnitRace("player")
    if not QuestData.Suits(id, class, race) then
        return false
    end
    local side = UnitFactionGroup("player") == "Horde" and "H" or "A"
    local givers = (get("Quest", id, "startedBy") or {})[1]
    if not givers or #givers == 0 then
        return true
    end
    for _, npc in ipairs(givers) do
        local friendly = get("Npc", npc, "friendlyToFaction")
        if not friendly or friendly:find(side, 1, true) then
            return true
        end
    end
    return false
end

--- Whether the character could accept a quest right now and has not done so.
---@param id number
---@return boolean
function QuestData.IsMissing(id)
    local log = C_QuestLog
    if not (log and log.IsOnQuest and log.IsQuestFlaggedCompleted and QuestData.Exists(id)) then
        return false
    end
    ---@param quest number
    local function isDone(quest)
        return ns.Plain(log.IsQuestFlaggedCompleted(quest)) == true
    end
    if ns.Plain(log.IsOnQuest(id)) ~= false or isDone(id) or UnitLevel("player") < QuestData.RequiredLevel(id)
        or not QuestData.IsForPlayer(id) then
        return false
    end
    for _, group in ipairs(QuestData.Prerequisites(id)) do
        local isFulfilled = false
        for _, needed in ipairs(group) do
            isFulfilled = isFulfilled or isDone(needed)
        end
        if not isFulfilled then
            return false
        end
    end
    return true
end

---@type table<number, number>|nil
local mapByArea

--- QuestieDB counts in areas, the game's maps have ids of their own.
---@param area number
---@return number|nil
local function mapOf(area)
    if not mapByArea then
        mapByArea = {}
        local zones = lib().Support and lib().Support.Get("ZoneDB")
        for _, field in ipairs({ "areaIdToUiMapId", "areaIdToUiMapIdOverride" }) do
            local code = zones and zones.private and zones.private[field]
            local chunk = type(code) == "string" and loadstring(code)
            for key, map in pairs(chunk and chunk() or type(code) == "table" and code or {}) do
                mapByArea[key] = map
            end
        end
    end
    local map = mapByArea[area]
    local info = map and map > 0 and C_Map.GetMapInfo(map)
    return info and info.mapType == Enum.UIMapType.Zone and map or nil
end

QuestData.MapOf = mapOf

--- The spot with the most spawns around it.
---@param spawns table<number, number[][]>|nil
---@param name string|nil
---@param isNpc boolean
---@return GFPlace
local function placeOf(spawns, name, isNpc)
    ---@type GFPlace
    local best = { name = name or "?", isNpc = isNpc }
    local bestCount, total = 0, 0
    for area, points in pairs(spawns or {}) do
        local map = mapOf(area)
        if map then
            total = total + #points
            for i = 1, #points, math.max(1, math.floor(#points / 20)) do
                local x, y = points[i][1], points[i][2]
                local count = 0
                for _, other in ipairs(points) do
                    if math.abs(other[1] - x) + math.abs(other[2] - y) <= CLUSTER then
                        count = count + 1
                    end
                end
                if x >= 0 and (count > bestCount or count == bestCount and map < best.map) then
                    best.map, best.x, best.y, bestCount = map, x, y, count
                end
            end
        end
    end
    best.isOnly = bestCount > 0 and total == 1
    return best
end

---@param entity "Npc"|"Object"
---@param id number
---@return GFPlace
local function entityPlace(entity, id)
    return placeOf(get(entity, id, "spawns"), get(entity, id, "name"), entity == "Npc")
end

---@param people table|nil  { npcs, objects, items }
---@return GFPlace|nil
local function giverPlace(people)
    ---@type GFPlace|nil
    local fallback
    for index, entity in ipairs({ "Npc", "Object" }) do
        for _, id in ipairs(people and people[index] or {}) do
            local place = entityPlace(entity, id)
            if place.map then
                return place
            end
            fallback = fallback or place
        end
    end
    return fallback
end

---@param id number
---@return GFPlace|nil  nil if no person or object gives the quest
function QuestData.Start(id)
    return giverPlace(get("Quest", id, "startedBy"))
end

---@param id number
---@return GFPlace|nil
function QuestData.Finish(id)
    return giverPlace(get("Quest", id, "finishedBy"))
end

---@param id number
---@return GFObjectiveInfo[]
function QuestData.Objectives(id)
    local objectives = get("Quest", id, "objectives") or {}
    ---@type GFObjectiveInfo[]
    local result = {}
    for _, creature in pairs(objectives[1] or {}) do
        local place = entityPlace("Npc", creature[1])
        result[#result + 1] = { kind = "kill", name = place.name, place = place, sources = { { "Npc", creature[1] } } }
    end
    for _, object in pairs(objectives[2] or {}) do
        local place = entityPlace("Object", object[1])
        result[#result + 1] = { kind = "object", name = place.name, place = place, sources = { { "Object", object[1] } } }
    end
    for _, item in pairs(objectives[3] or {}) do
        local place
        ---@type { [1]: "Npc"|"Object", [2]: number }[]
        local sources = {}
        local npcs, things = get("Item", item[1], "npcDrops") or {}, get("Item", item[1], "objectDrops") or {}
        for _, npc in ipairs(npcs) do
            local found = entityPlace("Npc", npc)
            place = place or found.map and found or nil
            sources[#sources + 1] = { "Npc", npc }
        end
        for _, object in ipairs(things) do
            place = place or entityPlace("Object", object)
            sources[#sources + 1] = { "Object", object }
        end
        if place and #npcs + #things > 1 then
            place.isOnly = false
        end
        result[#result + 1] = { kind = "item", name = get("Item", item[1], "name"), place = place, item = item[1], sources = sources }
    end
    for _, kill in pairs(objectives[5] or {}) do
        local npc = type(kill[1]) == "table" and kill[1][1] or kill[1]
        ---@type { [1]: "Npc"|"Object", [2]: number }[]
        local sources = {}
        for _, each in ipairs(type(kill[1]) == "table" and kill[1] or { kill[1] }) do
            sources[#sources + 1] = type(each) == "number" and { "Npc", each } or nil
        end
        local place = type(npc) == "number" and entityPlace("Npc", npc) or nil
        result[#result + 1] = { kind = "kill", name = kill[3] or place and place.name, place = place, sources = sources }
    end
    local trigger = get("Quest", id, "triggerEnd")
    if trigger then
        result[#result + 1] = { kind = "event", name = trigger[1], place = placeOf(trigger[2], trigger[1], false) }
    end
    return result
end

--- Every spot where an item is found. What merchants sell is not looked for there.
---@param id number
---@return GFSpot[]
function QuestData.ItemSpots(id)
    if #(get("Item", id, "vendors") or {}) > 0 then
        return {}
    end
    ---@type { [1]: "Npc"|"Object", [2]: number }[]
    local sources = {}
    for _, npc in ipairs(get("Item", id, "npcDrops") or {}) do
        sources[#sources + 1] = { "Npc", npc }
    end
    for _, object in ipairs(get("Item", id, "objectDrops") or {}) do
        sources[#sources + 1] = { "Object", object }
    end
    return QuestData.Spots({ kind = "item", sources = sources })
end

--- Every spot where somebody or something is that an objective asks for.
---@param objective GFObjectiveInfo
---@return GFSpot[]
function QuestData.Spots(objective)
    ---@type GFSpot[]
    local spots = {}
    local sources = objective.sources or {}
    for _, source in ipairs(#sources <= MAX_SOURCES and sources or {}) do
        for area, points in pairs(get(source[1], source[2], "spawns") or {}) do
            local map = mapOf(area)
            for _, point in ipairs(map and points or {}) do
                local wx, wy, instance = ns.World.Library():GetWorldCoordinatesFromZone(point[1] / 100, point[2] / 100, map)
                if point[1] >= 0 and wx and wy and instance then
                    spots[#spots + 1] = { wx = wx, wy = wy, instance = instance, zone = map, x = point[1], y = point[2] }
                end
            end
        end
    end
    return spots
end

--- What to do for one objective, as an order.
---@param objective GFObjectiveInfo
---@return string|nil
local function orderFor(objective)
    local L, place = ns.L, objective.place
    if not objective.name then
        return nil
    end
    if objective.kind == "item" and place and place.name and place.name ~= objective.name then
        return (place.isNpc and L.OWN_LOOT or L.OWN_GATHER):format(place.name, objective.name)
    end
    return (({ kill = L.OWN_KILL, object = L.OWN_USE, item = L.OWN_GET })[objective.kind] or "%s"):format(objective.name)
end

---@type table<number, { name: string|nil, text: string|nil }[]>
local ordersOf = {}

--- What to do for each objective of a quest.
---@param id number
---@return { name: string|nil, text: string|nil }[]
function QuestData.Orders(id)
    if not ordersOf[id] then
        local orders = {}
        for i, objective in ipairs(QuestData.Objectives(id)) do
            orders[i] = { name = objective.name, text = orderFor(objective) }
        end
        ordersOf[id] = orders
    end
    return ordersOf[id]
end

--- Which objective of a quest a text is about. The game may count them in another order than the guide, so the name
--- decides. The longest one wins, because one name can be part of another.
---@param id number
---@param text string
---@return number|nil
function QuestData.ObjectiveIn(id, text)
    local orders = QuestData.Orders(id)
    ---@type number|nil
    local best
    for i, order in ipairs(orders) do
        if order.name and text:find(order.name, 1, true) and (not best or #order.name > #orders[best].name) then
            best = i
        end
    end
    return best or #orders == 1 and 1 or nil
end

--- What a quest asks for, for guides that do not say it themselves.
---@param id number
---@return string|nil
function QuestData.Task(id)
    local orders, seen = {}, {}
    for _, each in ipairs(QuestData.Orders(id)) do
        local order = each.text
        if order and not seen[order] then
            seen[order] = true
            orders[#orders + 1] = order
        end
    end
    if #orders > 0 then
        return table.concat(orders, ". ")
    end
    local lines = get("Quest", id, "objectivesText")
    local text = type(lines) == "table" and strtrim((table.concat(lines, " "):gsub("%s+", " "))) or ""
    return text ~= "" and text or nil
end

---@type table<string, string|false>
local titles = {}

--- A single objective, when the game does not tell its state.
---@param id number
---@param objective number|nil
---@return string|nil
function QuestData.ObjectiveTitle(id, objective)
    local name = QuestData.Name(id)
    if not name then
        return nil
    end
    local key = id .. ":" .. (objective or 0)
    if titles[key] == nil then
        local wanted = QuestData.Objectives(id)[objective or 0]
        titles[key] = wanted and wanted.name or false
    end
    return titles[key] and name .. ": " .. titles[key] or ns.L.OWN_COMPLETE:format(name)
end

---@type { id: number, name: string, key: string }[]|nil
local names
local isIndexing = false

--- Collects all quest names in small steps, then calls back.
---@param onReady fun()
function QuestData.Prepare(onReady)
    if names then
        onReady()
        return
    end
    if isIndexing or not lib() then
        return
    end
    isIndexing = true
    local ids, position = lib().Quest.GetAllIds(), 1
    local collected = {}
    local function step()
        for _ = 1, INDEX_STEP do
            local id = ids[position]
            if not id then
                names, isIndexing = collected, false
                onReady()
                return
            end
            position = position + 1
            local name = QuestData.Name(id)
            if name then
                collected[#collected + 1] = { id = id, name = name, key = name:lower() }
            end
        end
        C_Timer.After(0, step)
    end
    step()
end

---@return boolean
function QuestData.IsPrepared()
    return names ~= nil
end

--- Quests by name or number that the character can do, nearest to its level first.
---@param query string
---@param isWanted fun(id: number): boolean
---@return number[]
---@return boolean hasMore
function QuestData.Search(query, isWanted)
    local key, number = strtrim(query):lower(), tonumber(query)
    ---@type number[]
    local found = {}
    if key == "" or not names then
        return found, false
    end
    for _, entry in ipairs(names) do
        if (entry.id == number or entry.key:find(key, 1, true)) and isWanted(entry.id)
            and QuestData.IsForPlayer(entry.id) then
            found[#found + 1] = entry.id
        end
    end
    local level = UnitLevel("player")
    local distance = {}
    for _, id in ipairs(found) do
        distance[id] = math.abs((QuestData.Level(id) or level) - level)
    end
    table.sort(found, function(a, b)
        if distance[a] ~= distance[b] then
            return distance[a] < distance[b]
        end
        return a < b
    end)
    local hasMore = #found > MAX_RESULTS
    for i = #found, MAX_RESULTS + 1, -1 do
        found[i] = nil
    end
    return found, hasMore
end

--- Localized name of somebody or something.
---@param entity "Npc"|"Object"|"Item"
---@param id number
---@return string|nil
function QuestData.NameOf(entity, id)
    return lib() and get(entity, id, "name") or nil
end

--- Short name of a dungeon.
---@param area number
---@return string|nil
function QuestData.DungeonTag(area)
    return DUNGEONS[area]
end

--- Localized name of a dungeon from RestedXP's short name.
---@param tag string
---@return string|nil
function QuestData.DungeonName(tag)
    for area, known in pairs(DUNGEONS) do
        if known == tag then
            return C_Map.GetAreaInfo(area)
        end
    end
    return nil
end

---@type GFInstance[]|nil
local dungeons

--- Dungeons with their entrance and the quests the character can do there.
---@return GFInstance[]
function QuestData.Dungeons()
    if dungeons or not lib() then
        return dungeons or {}
    end
    dungeons = {}
    local zones = lib().Support and lib().Support.Get("ZoneDB")
    local known = zones and zones.private and zones.private.dungeons
    if type(known) ~= "table" then
        return dungeons
    end
    ---@type table<number, GFInstance>
    local byArea = {}
    for area, tag in pairs(DUNGEONS) do
        local data = known[area]
        local entrance = data and data[4] and data[4][1]
        local map = entrance and mapOf(entrance[1])
        if map then
            local name = C_Map.GetAreaInfo(area) or data[1]
            ---@type GFInstance
            local entry = {
                area = area, tag = tag, name = name, map = map, x = entrance[2], y = entrance[3],
                quests = {}, level = 0,
            }
            byArea[area] = entry
            for _, other in ipairs(data[2] or {}) do
                byArea[other] = byArea[other] or entry
            end
        end
    end
    for _, id in ipairs(lib().Quest.GetAllIds()) do
        local entry = byArea[get("Quest", id, "zoneOrSort") or 0]
        if entry and QuestData.IsForPlayer(id) and QuestData.Level(id) then
            entry.quests[#entry.quests + 1] = id
        end
    end
    for area in pairs(DUNGEONS) do
        local entry = byArea[area]
        if entry and #entry.quests > 0 then
            local levels = {}
            for i, id in ipairs(entry.quests) do
                levels[i] = QuestData.Level(id)
            end
            table.sort(levels)
            entry.level = levels[math.ceil(#levels / 2)]
            dungeons[#dungeons + 1] = entry
        end
    end
    table.sort(dungeons, function(a, b)
        if a.level ~= b.level then
            return a.level < b.level
        end
        return a.area < b.area
    end)
    return dungeons
end
