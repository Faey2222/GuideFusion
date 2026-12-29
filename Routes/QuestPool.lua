local _, ns = ...

local QuestData = ns.QuestData

-- Every quest a guide could be made of: with its places, experience and what has to be done
-- before. Quests whose places are unknown are left out, those for groups unless wanted.
---@class GFQuestPool
local Pool = {}
ns.QuestPool = Pool

---@class GFPoolPlace: GFPlace
---@field wx number
---@field wy number
---@field instance number

---@class GFPoolQuest
---@field id number
---@field level number
---@field minLevel number
---@field maxLevel number|nil
---@field xp number              at the level of the quest
---@field kills number           estimate
---@field start GFPoolPlace
---@field finish GFPoolPlace
---@field objectives GFPoolPlace[]
---@field creatures string[]
---@field groups number[][]      one quest of each has to be turned in
---@field rivals number[]        doing one of these rules the quest out
---@field state "log"|"ready"|nil  the character has it already
---@field isGroup boolean        too hard alone
---@field isDoubtful boolean     the loaded guides know these levels but leave it out

---@class GFPoolWish
---@field party number            players who do the quests together, 1 alone
---@field groupQuests boolean
---@field skipCollect boolean     no long collecting
---@field lore GFLore|nil         what the loaded guides know

local KILLS, HARVEST = 10, 4
-- From this many things on collecting takes long.
local MANY = 4
-- Everything has to be this close to the person who gives the quest.
local MAX_LEG = 2600
-- Kinds of quests (GetQuestTagInfo): for a group, and those that are no levelling.
local GROUP_TAG = 1
---@type table<number, boolean>
local NEVER_TAGS = { [21] = true, [41] = true, [62] = true, [81] = true, [82] = true, [83] = true, [84] = true, [85] = true }
local LONE_FIELDS = { "requiredSkill", "requiredMinRep", "requiredMaxRep", "requiredSpell", "requiredSpecialization",
    "requiredSourceItems", "parentQuest", "requiredRanks" }

---@type table<number, number[]>|nil
local known

---@return table<number, number[]>  quest -> its level, its experience
local function rewards()
    if not known then
        local ok, module = pcall(QuestData.Support, "QuestXP")
        known = ok and type(module) == "table" and type(module.db) == "table" and module.db or nil
    end
    return known or {}
end

---@type table<number, { xp: number, level: number|nil, kills: number }>
local worth = {}

--- What a quest brings, for guides that contain it anyway.
---@param id number
---@return { xp: number, level: number|nil, kills: number }|nil  nil if unknown
function Pool.Worth(id)
    local reward = rewards()[id]
    if not (reward and reward[2]) then
        return nil
    end
    if not worth[id] then
        local objectives = QuestData.Get("Quest", id, "objectives") or {}
        local kills = 0
        for _, kind in ipairs({ 1, 2, 3, 5 }) do
            for _, objective in pairs(objectives[kind] or {}) do
                local isFight = kind == 1 or kind == 5
                    or kind == 3 and next(QuestData.Get("Item", objective[1], "npcDrops") or {}) ~= nil
                kills = kills + (isFight and KILLS or HARVEST)
            end
        end
        worth[id] = { xp = reward[2], level = QuestData.Level(id), kills = kills }
    end
    return worth[id]
end

---@param npc number
---@return boolean
local function isElite(npc)
    local rank = QuestData.Get("Npc", npc, "rank")
    return rank ~= nil and rank > 0 and rank < 4
end

--- How hard a quest is.
---@param id number
---@return "group"|"never"|nil
local function kindOf(id)
    local ask = C_QuestLog and C_QuestLog.GetQuestTagInfo or GetQuestTagInfo
    local ok, info = pcall(ask, id)
    local tag = ok and (type(info) == "table" and rawget(info, "tagID") or info)
    if type(tag) == "number" and NEVER_TAGS[tag] then
        return "never"
    elseif tag == GROUP_TAG then
        return "group"
    end
    local objectives = QuestData.Get("Quest", id, "objectives") or {}
    for _, creature in pairs(objectives[1] or {}) do
        if isElite(creature[1]) then
            return "group"
        end
    end
    for _, item in pairs(objectives[3] or {}) do
        local drops = QuestData.Get("Item", item[1], "npcDrops") or {}
        local isHard = #drops > 0 and #(QuestData.Get("Item", item[1], "objectDrops") or {}) == 0
        for _, npc in ipairs(drops) do
            if not isElite(npc) then
                isHard = false
                break
            end
        end
        if isHard then
            return "group"
        end
    end
    return nil
end

--- Whether a quest asks for many things that enemies drop. Each player needs their own.
---@param id number
---@return boolean
function Pool.IsLongCollecting(id)
    local isFromEnemies = false
    for _, item in pairs((QuestData.Get("Quest", id, "objectives") or {})[3] or {}) do
        isFromEnemies = isFromEnemies or next(QuestData.Get("Item", item[1], "npcDrops") or {}) ~= nil
    end
    if not isFromEnemies then
        return false
    end
    -- How many is only told in the text.
    local lines = QuestData.Get("Quest", id, "objectivesText")
    for number in (type(lines) == "table" and table.concat(lines, " ") or ""):gmatch("%d+") do
        if tonumber(number) >= MANY then
            return true
        end
    end
    return false
end

---@param place GFPlace|nil
---@return GFPoolPlace|nil
local function located(place)
    if not (place and place.map) then
        return nil
    end
    local wx, wy, instance = ns.Geo.ToWorld(place.map, place.x / 100, place.y / 100)
    if not wx then
        return nil
    end
    return {
        name = place.name, map = place.map, x = place.x, y = place.y, isNpc = place.isNpc,
        wx = wx, wy = wy, instance = instance,
    }
end

---@param a GFPoolPlace
---@param b GFPoolPlace
---@return boolean
local function isNear(a, b)
    return a.instance == b.instance and math.sqrt((a.wx - b.wx) ^ 2 + (a.wy - b.wy) ^ 2) <= MAX_LEG
end

---@param id number
---@param reward number[]|nil
---@param facts GFFacts
---@param wish GFPoolWish
---@return GFPoolQuest|nil
local function read(id, reward, facts, wish)
    local level = QuestData.Level(id)
    if not (reward and reward[2] and reward[2] > 0 and level) or facts.IsDone(id) then
        return nil
    end
    if (QuestData.Get("Quest", id, "zoneOrSort") or 0) <= 0 -- seasonal, profession, class
        or (QuestData.Get("Quest", id, "specialFlags") or 0) % 2 == 1 then -- repeatable
        return nil
    end
    for _, field in ipairs(LONE_FIELDS) do
        local value = QuestData.Get("Quest", id, field)
        if value and value ~= 0 and not (type(value) == "table" and next(value) == nil) then
            return nil
        end
    end
    if not QuestData.IsForPlayer(id) or facts.Suits and not facts.Suits(id) then
        return nil
    end
    local isTaken, lore = facts.IsOnQuest(id), wish.lore
    local kind = kindOf(id)
    local isGroup = kind == "group" or lore ~= nil and lore.group[id] == true
    if kind == "never" or isGroup and not wish.groupQuests
        or wish.skipCollect and not isTaken and Pool.IsLongCollecting(id) then
        return nil
    end
    local start, finish = located(QuestData.Start(id)), located(QuestData.Finish(id))
    if not (start and finish and isNear(start, finish)) then
        return nil
    end
    ---@type GFPoolPlace[], string[]
    local places, creatures = {}, {}
    local kills = 0
    for _, objective in ipairs(QuestData.Objectives(id)) do
        -- Fights for a common goal are shared, everything else each player does alone.
        local share = objective.kind == "kill" and wish.party or 1
        local place = located(objective.place)
        if not (place and isNear(start, place)) then
            return nil
        end
        places[#places + 1] = place
        kills = kills + (place.isNpc and KILLS or HARVEST) / share
        if place.isNpc then
            creatures[#creatures + 1] = place.name
        end
    end
    ---@type number[]
    local rivals = {}
    for _, other in ipairs(QuestData.Get("Quest", id, "exclusiveTo") or {}) do
        rivals[#rivals + 1] = other
    end
    -- Once the next quest of a chain is done this one is gone, and so is a mere signpost.
    rivals[#rivals + 1] = QuestData.Get("Quest", id, "nextQuestInChain")
    rivals[#rivals + 1] = QuestData.Get("Quest", id, "breadcrumbForQuestId")
    return {
        id = id, level = level, minLevel = QuestData.RequiredLevel(id),
        maxLevel = QuestData.Get("Quest", id, "requiredMaxLevel"), xp = reward[2], kills = kills,
        start = start, finish = finish, objectives = places, creatures = creatures,
        groups = QuestData.Prerequisites(id), rivals = rivals,
        isGroup = isGroup, isDoubtful = lore ~= nil and lore.levels[level] == true and not lore.quests[id],
        state = isTaken and (facts.IsReady(id) and "ready" or "log") or nil,
    }
end

--- Collects the quests. Has to run in a coroutine, `pause` gives the game time to breathe.
---@param facts GFFacts
---@param wish GFPoolWish
---@param pause fun(done: number, total: number)
---@return GFPoolQuest[]
function Pool.Read(facts, wish, pause)
    ---@type GFPoolQuest[]
    local quests = {}
    local reward, ids = rewards(), QuestData.AllIds()
    for i, id in ipairs(ids) do
        quests[#quests + 1] = read(id, reward[id], facts, wish)
        pause(i, #ids)
    end
    return quests
end
