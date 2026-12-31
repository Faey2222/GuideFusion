local _, ns = ...

-- How much of a guide the character has done already, counted by its quests. The quests of a
-- guide are only kept until the game is closed, never stored.
---@class GFProgress
local Progress = {}
ns.Progress = Progress

local READ_INTERVAL, COMBAT_WAIT = 0.02, 1
-- From here on a guide counts as finished: the rest is not worth the way.
local FINISHED = 0.85

---@type table<string, { revision: string, ids: number[] }>
local known = {}
---@type (fun())[]
local waiting = {}
local isReading = false

---@param ref GFGuideRef
---@return string
local function keyOf(ref)
    return ref.sourceId .. ":" .. ref.id
end

---@param ref GFGuideRef
---@param ids number[]|nil  quests that are turned in there
function Progress.Remember(ref, ids)
    known[keyOf(ref)] = { revision = ref.revision, ids = ids or {} }
end

---@param ids number[]
---@return number done
function Progress.Count(ids)
    local IsDone, done = ns.RouteAdapter.Facts().IsDone, 0
    for _, id in ipairs(ids) do
        done = done + (IsDone(id) and 1 or 0)
    end
    return done
end

---@param ref GFGuideRef
---@return number|nil done   nil while unknown
---@return number total
function Progress.Of(ref)
    local entry = known[keyOf(ref)]
    if not entry or entry.revision ~= ref.revision then
        return nil, 0
    end
    return Progress.Count(entry.ids), #entry.ids
end

--- Levels that the quests still open will bring. A guide for higher levels counts from its own
--- first level on, one that has begun from where the character stands.
---@param ref GFGuideRef
---@param ids number[]
---@param goals GFLevelGoal[]
---@return number|nil levels  nil while too little is known
---@return number from
function Progress.Estimate(ref, ids, goals)
    local Composer, IsDone = ns.Composer, ns.RouteAdapter.Facts().IsDone
    local info = ns.DungeonIndex.Get(ref)
    local from = math.max(Composer.PlayerLevel(), tonumber(ref.name:match("^(%d+)%s*%-")) or info and info.low or 1)
    ---@type { xp: number, level: number|nil, kills: number }[], table<number, number>
    local quests, reached = {}, {}
    local position, known, open = 1, 0, 0
    --- Levels to reach before the next quest.
    ---@param count number  quests of the guide turned in
    local function reach(count)
        while goals[position] and goals[position].after <= count do
            reached[#quests] = math.max(reached[#quests] or 0, goals[position].level)
            position = position + 1
        end
    end
    reach(0)
    for i, id in ipairs(ids) do
        if not IsDone(id) then
            open = open + 1
            local quest = ns.QuestPool.Worth(id)
            if quest then
                known, quests[#quests + 1] = known + 1, quest
            end
        end
        reach(i)
    end
    if known < open / 2 or #ids == 0 and #goals == 0 then
        return nil, from
    end
    return Composer.LevelAfter(quests, reached, from, Composer.Scale()) - from, from
end

---@param done number|nil
---@param total number
---@return boolean
function Progress.IsFinished(done, total)
    return done ~= nil and total > 0 and done / total >= FINISHED
end

-- Quests are never taken back, so a completed guide has to be counted only once.
---@type table<string, string>  key -> revision
local completed = {}

--- Remembers that the player went through an own guide to its end, whatever its quests say.
---@param route GFRoute
function Progress.MarkCompleted(route)
    GuideFusionRoutes.completed = GuideFusionRoutes.completed or {}
    GuideFusionRoutes.completed[route.id] = route.version
end

--- Quests of a guide that are done, and all there are.
---@param ref GFGuideRef
---@return number|nil done  nil while unknown
---@return number total
function Progress.CountOf(ref)
    local source = ns.Sources.Get(ref.sourceId)
    if source and source.CountDone then
        return source.CountDone(ref)
    end
    return Progress.Of(ref)
end

--- Whether the character is done with a guide. The running one is not yet.
---@param ref GFGuideRef
---@return boolean
function Progress.IsCompleted(ref)
    local active = ns.Sources.GetActive()
    if active and active.id == ref.id then
        return false
    end
    local key, marks = keyOf(ref), GuideFusionRoutes and GuideFusionRoutes.completed
    if completed[key] == ref.revision then
        return true
    end
    local route = marks and ns.Routes.Of(ref)
    if route and marks[route.id] == route.version then
        return true
    end
    local isFinished = Progress.IsFinished(Progress.CountOf(ref))
    completed[key] = isFinished and ref.revision or nil
    return isFinished
end

--- Guides the character may have done already, but whose quests are not known yet. Those for higher levels cannot be.
---@param refs GFGuideRef[]
---@return GFGuideRef[]
function Progress.Uncounted(refs)
    local level = UnitLevel("player")
    ---@type GFGuideRef[]
    local candidates = {}
    for _, ref in ipairs(refs) do
        local source, low = ns.Sources.Get(ref.sourceId), ns.RouteAdapter.Levels(ref)
        if source and not source.CountDone and (not low or low <= level) then
            candidates[#candidates + 1] = ref
        end
    end
    return Progress.Pending(candidates)
end

---@param refs GFGuideRef[]
---@return GFGuideRef[]
function Progress.Pending(refs)
    ---@type GFGuideRef[]
    local pending = {}
    for _, ref in ipairs(refs) do
        local entry = known[keyOf(ref)]
        if not entry or entry.revision ~= ref.revision then
            pending[#pending + 1] = ref
        end
    end
    return pending
end

--- Reads the guides that are not known yet, one by one. Pauses in combat.
---@param refs GFGuideRef[]
---@param onDone fun()|nil
function Progress.Read(refs, onDone)
    waiting[#waiting + 1] = onDone
    if isReading then
        return
    end
    isReading = true
    local pending, position = Progress.Pending(refs), 1

    local function step()
        local ref = pending[position]
        if not ref then
            isReading = false
            local callbacks = waiting
            waiting = {}
            for _, callback in ipairs(callbacks) do
                callback()
            end
            return
        end
        if not InCombatLockdown() then
            local source = ns.Sources.Get(ref.sourceId)
            local chapter = source and source.ReadChapter(ref)
            Progress.Remember(ref, chapter and chapter.questIds)
            position = position + 1
        end
        C_Timer.After(InCombatLockdown() and COMBAT_WAIT or READ_INTERVAL, step)
    end
    step()
end
