local _, ns = ...

-- Makes a guide out of single quests. It plays the way ahead: of all zones it picks the one
-- that brings the most experience for the time, walks through its quests, and goes on with
-- the level reached there. Pure logic without any game API.
---@class GFComposer
local Composer = {}
ns.Composer = Composer

---@class GFComposedTask
---@field kind "accept"|"complete"|"turnin"|"grind"
---@field quests GFPoolQuest[]      none to grind
---@field place GFPoolPlace|nil
---@field more GFPoolPlace[]|nil    further places of the same objectives
---@field level number              the character has here; to reach for "grind"

---@class GFComposedPart
---@field map number
---@field from number
---@field to number
---@field tasks GFComposedTask[]

---@class GFComposerStart
---@field level number       with the share of experience behind the point
---@field gate number        level the character really has, anything above has to be reached first
---@field point GFPathPoint|nil
---@field done table<number, boolean>      turned in by then
---@field reserved table<number, boolean>  other parts of the guide deal with them

-- Experience for each level up to 60. The real value of the current level corrects it.
local NEEDED = {
    400, 900, 1400, 2100, 2800, 3600, 4500, 5400, 6500, 7600, 8800, 10100, 11400, 12900, 14400, 16000, 17700, 19400,
    21300, 23200, 25200, 27300, 29400, 31700, 34000, 36400, 38900, 41400, 44300, 47400, 50800, 54500, 58600, 62800,
    67100, 71600, 76100, 80800, 85700, 90700, 95800, 101000, 106300, 111800, 117500, 123200, 129100, 135100, 141200,
    147500, 153900, 160400, 167100, 173900, 180800, 187900, 195000, 202300, 209800,
}
Composer.MAX_LEVEL = #NEEDED + 1

local WALK, MOUNTED, MOUNT_LEVEL, FLIGHT = 7, 11, 40, 28 -- yards per second
local KILL_SECONDS, TALK_SECONDS = 26, 8
-- What finished guides leave out usually has a catch, so it has to bring clearly more.
local DOUBT_SECONDS, DOUBT_YARDS = 90, 400
local JOURNEY_SECONDS, OTHER_CONTINENT_SECONDS = 150, 1100
local LOG_SIZE = 20
-- Quests this far above the character are too dangerous alone; one above costs a detour.
local TOO_HIGH, HARD_YARDS = 3, 350
-- After so many levels in one zone it is worth looking around again.
local STAY_LEVELS = 4
-- A zone has to bring at least this share of a level.
local WORTH_GOING = 0.25
local TRIALS = 4

---@class GFComposerState
---@field level number
---@field xp number         into the level
---@field point GFPathPoint|nil
---@field seconds number
---@field done table<number, boolean>

---@param level number
---@return number
function Composer.Needed(level)
    return NEEDED[level] or math.huge
end

---@param a GFPathPoint|nil
---@param b GFPathPoint|nil
---@return number yards
local function distance(a, b)
    if not (a and b) then
        return 0
    end
    if a.instance ~= b.instance then
        return math.huge
    end
    return math.sqrt((a.wx - b.wx) ^ 2 + (a.wy - b.wy) ^ 2)
end

---@param state GFComposerState
---@param place GFPathPoint
---@return number seconds
local function travelTime(state, place)
    local yards = distance(state.point, place)
    if yards == math.huge then
        return OTHER_CONTINENT_SECONDS
    end
    local walk = yards / (state.level >= MOUNT_LEVEL and MOUNTED or WALK)
    return math.min(walk, JOURNEY_SECONDS + yards / FLIGHT)
end

--- Experience for turning a quest in. It shrinks from six levels above the quest on.
---@param quest GFPoolQuest
---@param level number
---@return number
function Composer.Reward(quest, level)
    return quest.xp * math.max(0.1, math.min(1, 1 - 0.2 * (level - quest.level - 5)))
end

---@param quest GFPoolQuest
---@param level number
---@return number
local function killReward(quest, level)
    return quest.kills * (45 + 5 * quest.level) * math.max(0, math.min(1, 1 - (level - quest.level) / 8))
end

--- What the game wants for the current level compared with the table.
---@return number
function Composer.Scale()
    local needed, real = Composer.Needed(UnitLevel("player")), ns.Plain(UnitXPMax("player"))
    return type(real) == "number" and real > 0 and needed < math.huge and real / needed or 1
end

--- The level of the character with the part of the next one it has already.
---@return number
function Composer.PlayerLevel()
    local level, xp = UnitLevel("player"), ns.Plain(UnitXP("player"))
    local needed = Composer.Needed(level) * Composer.Scale()
    return level + (type(xp) == "number" and needed < math.huge and math.min(0.99, xp / needed) or 0)
end

---@param state GFComposerState
---@param amount number
---@param scale number
local function gain(state, amount, scale)
    state.xp = state.xp + amount
    while state.level < Composer.MAX_LEVEL and state.xp >= NEEDED[state.level] * scale do
        state.xp = state.xp - NEEDED[state.level] * scale
        state.level = state.level + 1
    end
end

--- The level after turning quests in one after the other, with the fights they ask for.
---@param quests { xp: number, level: number|nil, kills: number }[]
---@param goals table<number, number>  number of quests -> level that is reached by fighting then
---@param from number
---@param scale number
---@return number
function Composer.LevelAfter(quests, goals, from, scale)
    local level = math.floor(from)
    if level >= Composer.MAX_LEVEL then
        return level
    end
    ---@type { level: number, xp: number }
    local state = { level = level, xp = (from - level) * Composer.Needed(level) * scale }
    for i = 0, #quests do
        local quest = quests[i]
        if quest then
            -- Some quests always have the level of the character.
            local known = { xp = quest.xp, kills = quest.kills, level = quest.level or state.level }
            gain(state, killReward(known, state.level), scale)
            gain(state, Composer.Reward(known, state.level), scale)
        end
        if (goals[i] or 0) > state.level then
            state.level, state.xp = goals[i], 0
        end
    end
    if state.level >= Composer.MAX_LEVEL then
        return Composer.MAX_LEVEL
    end
    return state.level + state.xp / (Composer.Needed(state.level) * scale)
end

---@param quest GFPoolQuest
---@param level number
---@return boolean
local function suits(quest, level)
    return quest.level > level - 5 - math.floor(level / 10) and quest.level <= level + TOO_HIGH
        and quest.minLevel <= level and not (quest.maxLevel and quest.maxLevel > 0 and quest.maxLevel < level)
end

---@param quest GFPoolQuest
---@param done table<number, boolean>
---@return boolean
local function isOffered(quest, done)
    for _, rival in ipairs(quest.rivals) do
        if done[rival] then
            return false
        end
    end
    for _, group in ipairs(quest.groups) do
        local isMet = false
        for _, needed in ipairs(group) do
            isMet = isMet or done[needed] == true
        end
        if not isMet then
            return false
        end
    end
    return true
end

--- Adds what is not in the table to it, for looking ahead without changing the original.
---@param done table<number, boolean>
---@return table<number, boolean>
local function overlay(done)
    return setmetatable({}, { __index = done })
end

--- Order of the objectives, always on to the nearest.
---@param quest GFPoolQuest
---@param from GFPathPoint|nil
---@return GFPoolPlace[] places
---@return number yards
local function roundOf(quest, from)
    ---@type GFPoolPlace[], GFPoolPlace[]
    local open, places = {}, {}
    for i, place in ipairs(quest.objectives) do
        open[i] = place
    end
    local yards = 0
    while #open > 0 do
        local best, bestYards = 1, math.huge
        for i, place in ipairs(open) do
            local way = distance(from, place)
            if way < bestYards then
                best, bestYards = i, way
            end
        end
        from = table.remove(open, best)
        places[#places + 1] = from
        yards = yards + (bestYards < math.huge and bestYards or 0)
    end
    return places, yards
end

--- Walks through a zone: always on to what is nearest, as long as something suits.
---@param before GFComposerState
---@param quests GFPoolQuest[]
---@param limit number      level to stop at
---@param scale number
---@param pause fun()
---@return GFComposedTask[]
---@return GFComposerState
local function tour(before, quests, limit, scale, pause)
    ---@type GFComposerState
    local state = {
        level = before.level, xp = before.xp, point = before.point, seconds = before.seconds, done = overlay(before.done),
    }
    local stay = math.min(limit, before.level + STAY_LEVELS)
    ---@type table<GFPoolQuest, "log"|"ready">
    local log = {}
    local logged = 0
    ---@type GFPoolQuest[]
    local open = {}
    for _, quest in ipairs(quests) do
        if not state.done[quest.id] then
            open[#open + 1] = quest
            if quest.state then
                log[quest], logged = quest.state, logged + 1
            end
        end
    end
    ---@type GFComposedTask[]
    local tasks = {}
    while state.level < limit do
        pause()
        ---@type GFPoolQuest|nil
        local best
        local bestCost, bestIndex = math.huge, 0
        ---@type "accept"|"complete"|"turnin"
        local kind = "accept"
        for i, quest in ipairs(open) do
            local held = log[quest]
            local step = not held and "accept" or held == "log" and "complete" or "turnin"
            ---@type GFPoolPlace|nil
            local goal
            local cost = 0
            if step == "accept" then
                if logged < LOG_SIZE and state.level < stay and suits(quest, state.level) and isOffered(quest, state.done) then
                    goal = quest.start
                    cost = quest.isDoubtful and DOUBT_YARDS or 0
                end
            elseif step == "complete" then
                cost = HARD_YARDS * math.max(0, quest.level - state.level - 1)
                for _, place in ipairs(quest.objectives) do
                    if not goal or distance(state.point, place) < distance(state.point, goal) then
                        goal = place
                    end
                end
                goal = goal or quest.finish
            else
                goal = quest.finish
            end
            if goal then
                cost = math.min(1e9, cost + distance(state.point, goal))
                if cost < bestCost then
                    best, bestCost, bestIndex, kind = quest, cost, i, step
                end
            end
        end
        if not best then
            break
        end
        local place = kind == "accept" and best.start or best.finish
        ---@type GFPoolPlace[]|nil
        local more
        if kind == "complete" then
            local places, yards = roundOf(best, state.point)
            if #places > 0 then
                state.seconds = state.seconds + travelTime(state, places[1])
                    + math.max(0, yards - distance(state.point, places[1])) / WALK + best.kills * KILL_SECONDS
                    + (best.isDoubtful and DOUBT_SECONDS or 0)
                place, more = places[1], {}
                for i = 2, #places do
                    more[i - 1] = places[i]
                end
                state.point = places[#places]
                gain(state, killReward(best, state.level), scale)
                tasks[#tasks + 1] = { kind = kind, quests = { best }, place = place, more = more, level = state.level }
            end
            log[best] = "ready"
        else
            state.seconds = state.seconds + travelTime(state, place) + TALK_SECONDS
            state.point = place
            tasks[#tasks + 1] = { kind = kind, quests = { best }, place = place, level = state.level }
            if kind == "accept" then
                log[best], logged = #best.objectives > 0 and "log" or "ready", logged + 1
            else
                gain(state, Composer.Reward(best, state.level), scale)
                state.done[best.id], logged = true, logged - 1
                table.remove(open, bestIndex)
                log[best] = nil
            end
        end
    end
    if next(log) then
        -- The level was reached on the way: what is not turned in need not be begun.
        ---@type GFComposedTask[]
        local needed = {}
        for _, task in ipairs(tasks) do
            if not log[task.quests[1]] then
                needed[#needed + 1] = task
            end
        end
        tasks = needed
    end
    return tasks, state
end

--- Quick estimate of what a zone brings per second.
---@param state GFComposerState
---@param quests GFPoolQuest[]
---@return number
local function promise(state, quests)
    local amount, seconds = 0, 0
    ---@type GFPoolPlace|nil
    local first
    for _, quest in ipairs(quests) do
        if not state.done[quest.id] and suits(quest, state.level) and isOffered(quest, state.done) then
            first = first or quest.start
            amount = amount + Composer.Reward(quest, state.level) + killReward(quest, state.level)
            seconds = seconds + quest.kills * KILL_SECONDS + 90 + (quest.isDoubtful and DOUBT_SECONDS or 0)
        end
    end
    return first and amount / (seconds + travelTime(state, first)) or 0
end

--- Quests at the same person become one step.
---@param tasks GFComposedTask[]
---@return GFComposedTask[]
local function joined(tasks)
    ---@type GFComposedTask[]
    local result = {}
    for _, task in ipairs(tasks) do
        local last = result[#result]
        if last and last.kind == task.kind and task.kind ~= "complete" and task.kind ~= "grind"
            and last.place.name == task.place.name and last.place.map == task.place.map
            and last.place.x == task.place.x and last.place.y == task.place.y then
            last.quests[#last.quests + 1] = task.quests[1]
        else
            result[#result + 1] = task
        end
    end
    return result
end

--- Puts "reach level x" before the first quest that would not be offered earlier. It is
--- passed by itself if the character is far enough, and holds a slower one back.
---@param tasks GFComposedTask[]
---@param gate number
---@return GFComposedTask[]
---@return number gate
local function gated(tasks, gate)
    ---@type GFComposedTask[]
    local result = {}
    for _, task in ipairs(tasks) do
        local needed = gate
        for _, quest in ipairs(task.kind == "accept" and task.quests or {}) do
            needed = math.max(needed, quest.minLevel)
        end
        if task.kind == "grind" then
            gate = math.max(gate, task.level)
        elseif needed > gate then
            gate = needed
            result[#result + 1] = { kind = "grind", quests = {}, level = gate }
        end
        result[#result + 1] = task
    end
    return result, gate
end

--- The way from one level to another.
---@param pool GFPoolQuest[]
---@param start GFComposerStart
---@param target number
---@param scale number  of the experience for a level compared with the table
---@param pause fun(level: number)
---@return GFComposedPart[]
---@return GFPathPoint|nil last
function Composer.Compose(pool, start, target, scale, pause)
    ---@type table<number, GFPoolQuest[]>, number[]
    local zones, maps = {}, {}
    for _, quest in ipairs(pool) do
        if not start.reserved[quest.id] and not start.done[quest.id] then
            local map = quest.start.map
            if not zones[map] then
                zones[map], maps[#maps + 1] = {}, map
            end
            table.insert(zones[map], quest)
        end
    end
    table.sort(maps)
    local level = math.floor(start.level)
    ---@type GFComposerState
    local state = {
        level = level, xp = (start.level - level) * Composer.Needed(level) * scale, point = start.point, seconds = 0,
        done = overlay(start.done),
    }
    local function breathe() pause(state.level) end
    ---@type GFComposedPart[]
    local parts = {}
    local gate = start.gate
    while state.level < target do
        breathe()
        ---@type { map: number, rate: number }[]
        local ranking = {}
        for _, map in ipairs(maps) do
            local rate = promise(state, zones[map])
            if rate > 0 then
                ranking[#ranking + 1] = { map = map, rate = rate }
            end
        end
        table.sort(ranking, function(a, b)
            if a.rate ~= b.rate then
                return a.rate > b.rate
            end
            return a.map < b.map
        end)
        -- Only walking through the best ones shows which is worth it.
        ---@type number|nil, GFComposedTask[]|nil, GFComposerState|nil
        local bestMap, bestTasks, bestState
        local bestRate, needed, tried = 0, Composer.Needed(state.level) * scale, 0
        for _, candidate in ipairs(ranking) do
            if tried >= TRIALS then
                break
            end
            local tasks, after = tour(state, zones[candidate.map], target, scale, breathe)
            local amount = after.xp - state.xp
            for passed = state.level, after.level - 1 do
                amount = amount + Composer.Needed(passed) * scale
            end
            if #tasks > 0 and amount >= needed * WORTH_GOING then
                tried = tried + 1
                local rate = amount / math.max(1, after.seconds - state.seconds)
                if rate > bestRate then
                    bestMap, bestTasks, bestState, bestRate = candidate.map, tasks, after, rate
                end
            end
        end
        local last = parts[#parts]
        if bestMap and bestTasks and bestState then
            local from = state.level
            bestTasks, gate = gated(joined(bestTasks), gate)
            state = bestState
            if last and last.map == bestMap then
                for _, task in ipairs(bestTasks) do
                    last.tasks[#last.tasks + 1] = task
                end
                last.to = state.level
            else
                parts[#parts + 1] = { map = bestMap, from = from, to = state.level, tasks = bestTasks }
            end
        else
            -- Nothing suits any more: fight up to the next level where the character is.
            state.level, state.xp = state.level + 1, 0
            gate = math.max(gate, state.level)
            local before = last and last.tasks[#last.tasks]
            if before and before.kind == "grind" then
                before.level = state.level
            elseif last then
                last.tasks[#last.tasks + 1] = { kind = "grind", quests = {}, place = nil, level = state.level }
            else
                parts[1] = {
                    map = 0, from = state.level - 1, to = state.level,
                    tasks = { { kind = "grind", quests = {}, level = state.level } },
                }
                last = parts[1]
            end
            last.to = state.level
        end
    end
    return parts, state.point
end
