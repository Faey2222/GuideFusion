local _, ns = ...

local Adapter, Planner, QuestData, Vault, Sources = ns.RouteAdapter, ns.Planner, ns.QuestData, ns.Vault, ns.Sources

-- The player's own routes: made from a guide chain, adapted to the character, stored
-- with all their steps. They do not need the original guides any more.
---@class GFRoutes
---@field list table<string, GFRoute>
local Routes = { list = {} }
ns.Routes = Routes

---@class GFRoute
---@field id string
---@field name string
---@field version number
---@field chapterNames string[]
---@field steps GFStep[]                  everything the guides offered, in order
---@field options GFRouteOptions
---@field quests number[]                 own quests
---@field dungeons number[]               own dungeons (areas)
---@field ownSteps table<string, GFStep[]>
---@field entries GFPlanEntry[]           the finished route
---@field dropped GFDropped[]
---@field omitted GFOmitted[]|nil         steps left out, unknown in routes of older versions
---@field nextUid number
---@field isDraft boolean|nil             never saved
---@field isComposed boolean|nil          made without picking a guide, see Routes/Ideal.lua
---@field reach number|nil                level a composed route leads to
---@field share string|nil                number of a guide the group has in common, see Routes/Party.lua
---@field shareLevel number|nil
---@field shareTarget number|nil
---@field hasGroupQuests boolean|nil
---@field origin string|nil               what a route from another addon was made for
---@field recipe GFRecipeChapter[]|nil    how it was put together, see Routes/Recipe.lua

local MAX_CHAPTERS = 60
local MAX_PREREQUISITES = 12
local MAX_DUNGEON_PREREQUISITES = 2
local DUNGEON_LEVEL_ROOM = 2
local RESTORE_CHECK_SECONDS = 6
local RETRY_SECONDS, MAX_RETRIES = 5, 24

---@return table
local function store()
    GuideFusionRoutes = GuideFusionRoutes or {}
    GuideFusionRoutes.list = GuideFusionRoutes.list or {}
    return GuideFusionRoutes
end

---@param text string
local function say(text)
    print("|cff18d2ffGuideFusion|r: " .. text)
end

---@param entries GFPlanEntry[]
---@param step GFStep
---@return number|nil
local function indexOf(entries, step)
    for i, entry in ipairs(entries) do
        if entry.step == step then
            return i
        end
    end
    return nil
end

--- Quests the guides of the route deal with themselves.
---@param route GFRoute
---@return table<number, boolean>
local function guideQuests(route)
    local known = {}
    for _, step in ipairs(route.steps) do
        if not step.dungeon or route.options.dungeons[step.dungeon] then
            for _, id in ipairs(step.accepts) do
                known[id] = true
            end
        end
    end
    return known
end

--- Unfinished prerequisites of a quest, first things first.
---@param id number
---@param isCovered fun(id: number): boolean  done or part of the route
---@param limit number
---@return number[]|nil  nil if there are too many
local function missingChain(id, isCovered, limit)
    ---@type number[]
    local chain = {}
    local seen = { [id] = true }
    local isTooLong = false

    ---@param quest number
    local function collect(quest)
        for _, group in ipairs(QuestData.Prerequisites(quest)) do
            local isMet, candidate = false, nil
            for _, needed in ipairs(group) do
                isMet = isMet or seen[needed] == true or isCovered(needed)
                if not candidate and QuestData.Exists(needed) and QuestData.IsForPlayer(needed) then
                    candidate = needed
                end
            end
            if not isMet and candidate then
                seen[candidate] = true
                if #chain >= limit then
                    isTooLong = true
                    return
                end
                collect(candidate)
                chain[#chain + 1] = candidate
            end
        end
    end
    collect(id)
    return (not isTooLong and #chain <= limit) and chain or nil
end

---@param id number
---@return { id: number, name: string, objectives: number }
---@return GFObjectiveInfo[]
local function questInfo(id)
    local objectives = QuestData.Objectives(id)
    return { id = id, name = QuestData.Name(id) or tostring(id), objectives = #objectives }, objectives
end

--- Accept, do, turn in.
---@param id number
---@return GFOwnStep[]
local function questSteps(id)
    local info, objectives = questInfo(id)
    ---@type GFOwnStep[]
    local own = { { kind = "accept", quests = { info }, place = QuestData.Start(id) } }
    if #objectives > 0 then
        ---@type GFPlace|nil, GFPlace[], string[]
        local place, more, creatures = nil, {}, {}
        for _, objective in ipairs(objectives) do
            if objective.place and objective.place.map then
                if place then
                    more[#more + 1] = objective.place
                else
                    place = objective.place
                end
            end
            if objective.place and objective.place.isNpc then
                creatures[#creatures + 1] = objective.place.name
            end
        end
        own[2] = { kind = "complete", quests = { info }, place = place, more = more, creatures = creatures }
    end
    own[#own + 1] = { kind = "turnin", quests = { info }, place = QuestData.Finish(id) }
    return own
end

---@param route GFRoute
---@param key string
---@param own GFOwnStep[]
---@return GFStep[]
local function makeSteps(route, key, own)
    local steps = Adapter.MakeSteps(own, route.nextUid)
    route.nextUid = route.nextUid + #steps
    for _, step in ipairs(steps) do
        step.own = key
    end
    return steps
end

--- What the entries already contain.
---@class GFCoverage
---@field steps table<number, boolean>    step uids
---@field turnins table<number, number>   quest -> index of the entry that turns it in
---@field byOthers table<number, boolean> quests turned in by steps without the given key

---@param entries GFPlanEntry[]
---@param isOwnStep fun(step: GFStep, id: number): boolean  steps that do not count as others
---@return GFCoverage
local function coverageOf(entries, isOwnStep)
    ---@type GFCoverage
    local coverage = { steps = {}, turnins = {}, byOthers = {} }
    for i, entry in ipairs(entries) do
        coverage.steps[entry.step.uid] = true
        for _, id in ipairs(entry.step.turnins) do
            if not (entry.without and entry.without[id]) then
                coverage.turnins[id] = i
                coverage.byOthers[id] = coverage.byOthers[id] or not isOwnStep(entry.step, id)
            end
        end
    end
    return coverage
end

--- Leaves out what is done, placed already or done by other steps of the route.
---@param steps GFStep[]
---@param facts GFFacts
---@param coverage GFCoverage
---@return GFStep[]
local function openSteps(steps, facts, coverage)
    ---@param id number
    ---@param isAccept boolean
    ---@return boolean
    local function isSettled(id, isAccept)
        return coverage.byOthers[id] == true or facts.IsDone(id) or (isAccept and facts.IsOnQuest(id))
    end
    ---@type GFStep[]
    local open = {}
    for _, step in ipairs(steps) do
        local quests, settled = 0, 0
        for _, list in ipairs({ step.accepts, step.completes, step.turnins }) do
            for _, id in ipairs(list) do
                quests = quests + 1
                settled = settled + (isSettled(id, list == step.accepts) and 1 or 0)
            end
        end
        if not coverage.steps[step.uid] and (quests == 0 or settled < quests) then
            open[#open + 1] = step
        end
    end
    return open
end

--- A quest can only follow the steps that turn in its prerequisites.
---@param steps GFStep[]
---@param coverage GFCoverage
---@param first number
---@return number  first possible gap
local function gapAfterPrerequisites(steps, coverage, first)
    for _, step in ipairs(steps) do
        for _, id in ipairs(step.accepts) do
            for _, group in ipairs(QuestData.Prerequisites(id)) do
                for _, needed in ipairs(group) do
                    first = math.max(first, coverage.turnins[needed] or 0)
                end
            end
        end
    end
    return first
end

--- Adds a quest and what has to be done before it.
---@param route GFRoute
---@param entries GFPlanEntry[]
---@param facts GFFacts
---@param first number  gap after the passed steps
---@param id number
local function addQuest(route, entries, facts, first, id)
    local coverage = coverageOf(entries, function(step, quest) return step.own == "quest" .. quest end)
    local chain = missingChain(id, function(needed)
        return facts.IsDone(needed) or coverage.byOthers[needed] == true
    end, MAX_PREREQUISITES) or {}
    chain[#chain + 1] = id
    ---@type GFStep[]
    local sequence = {}
    for _, quest in ipairs(chain) do
        -- Every quest keeps its steps, so that their numbers stay the same.
        local key = "quest" .. quest
        route.ownSteps[key] = route.ownSteps[key] or makeSteps(route, key, questSteps(quest))
        for _, step in ipairs(openSteps(route.ownSteps[key], facts, coverage)) do
            sequence[#sequence + 1] = step
        end
    end
    if #sequence > 0 then
        Planner.Insert(entries, sequence, {
            from = gapAfterPrerequisites(sequence, coverage, first), to = #entries,
            minLevel = QuestData.RequiredLevel(id),
            level = QuestData.Level(id) or facts.level, playerLevel = facts.level,
        })
    end
end

---@param route GFRoute
---@param dungeon GFInstance
---@param facts GFFacts
---@param known table<number, boolean>  quests the route deals with already
---@return table<string, GFStep[]>  keys: run, before, after
local function dungeonSteps(route, dungeon, facts, known)
    ---@type GFOwnStep[]
    local run = { {
        kind = "enter", quests = {}, dungeon = { area = dungeon.area, name = dungeon.name },
        place = { name = dungeon.name, map = dungeon.map, x = dungeon.x, y = dungeon.y, isNpc = false },
    } }
    local complete = { kind = "complete", quests = {} }
    ---@type GFOwnStep[], GFOwnStep[]
    local before, after = {}, {}
    ---@type number[]  number of the quest each step before the dungeon belongs to
    local sequences = {}
    ---@type table<number, boolean>
    local planned = {}
    for _, id in ipairs(dungeon.quests) do
        local chain = missingChain(id, function(needed)
            return facts.IsDone(needed) or known[needed] == true or planned[needed] == true
        end, MAX_DUNGEON_PREREQUISITES)
        local isDropped = route.options.drop[id] == true
        for _, needed in ipairs(chain or {}) do
            isDropped = isDropped or route.options.drop[needed] == true
        end
        local start = QuestData.Start(id)
        if chain and not isDropped and start and start.map and not known[id] and not planned[id] and not facts.IsDone(id)
            and QuestData.RequiredLevel(id) <= math.max(facts.level, dungeon.level + DUNGEON_LEVEL_ROOM) then
            for _, needed in ipairs(chain) do
                planned[needed] = true
                for _, step in ipairs(questSteps(needed)) do
                    before[#before + 1] = step
                end
            end
            planned[id] = true
            local info = questInfo(id)
            before[#before + 1] = { kind = "accept", quests = { info }, place = start }
            if info.objectives > 0 then
                complete.quests[#complete.quests + 1] = info
            end
            after[#after + 1] = { kind = "turnin", quests = { info }, place = QuestData.Finish(id) }
            for i = #sequences + 1, #before do
                sequences[i] = id
            end
        end
    end
    if #complete.quests > 0 then
        run[2] = complete
    end
    local key = "dungeon" .. dungeon.area
    local steps = makeSteps(route, key, before)
    for i, step in ipairs(steps) do
        step.sequence = sequences[i]
    end
    return {
        [key .. "run"] = makeSteps(route, key, run),
        [key .. "before"] = steps,
        [key .. "after"] = makeSteps(route, key, after),
    }
end

---@param area number
---@return GFInstance|nil
local function dungeonByArea(area)
    for _, dungeon in ipairs(QuestData.Dungeons()) do
        if dungeon.area == area then
            return dungeon
        end
    end
    return nil
end

---@param route GFRoute
---@param entries GFPlanEntry[]
---@param facts GFFacts
---@param first number  gap after the passed steps
---@param area number
local function addDungeon(route, entries, facts, first, area)
    local dungeon = dungeonByArea(area)
    local key = "dungeon" .. area
    local coverage = coverageOf(entries, function(step) return step.own == key end)
    if not route.ownSteps[key .. "run"] then
        if not dungeon then
            return
        end
        for part, steps in pairs(dungeonSteps(route, dungeon, facts, coverage.byOthers)) do
            route.ownSteps[part] = steps
        end
    end
    local level = dungeon and dungeon.level or facts.level
    ---@param from number
    ---@param to number
    ---@param minLevel number
    ---@return GFPlaceLimits
    local function limits(from, to, minLevel)
        return { from = from, to = to, minLevel = minLevel, level = level, playerLevel = facts.level }
    end
    local run = openSteps(route.ownSteps[key .. "run"], facts, coverage)
    local before = openSteps(route.ownSteps[key .. "before"], facts, coverage)
    local firstRun, lastRun
    if #run > 0 then
        -- Not before all of its quests can be accepted.
        Planner.Insert(entries, run, limits(gapAfterPrerequisites(before, coverage, first), #entries, level))
        firstRun, lastRun = run[1], run[#run]
    end
    -- Quests one by one: each has its own best place on the way.
    local position = 1
    while before[position] do
        local quest = before[position].sequence
        ---@type GFStep[]
        local sequence = {}
        while before[position] and before[position].sequence == quest do
            sequence[#sequence + 1] = before[position]
            position = position + 1
        end
        local latest = firstRun and indexOf(entries, firstRun) - 1 or #entries
        local earliest = gapAfterPrerequisites(sequence,
            coverageOf(entries, function(step) return step.own == key end), first)
        Planner.Insert(entries, sequence,
            limits(math.min(earliest, latest), latest, QuestData.RequiredLevel(quest)))
    end
    for _, step in ipairs(openSteps(route.ownSteps[key .. "after"], facts, coverage)) do
        Planner.Insert(entries, { step }, limits(lastRun and indexOf(entries, lastRun) or first, #entries, 1))
    end
end

--- Builds the route anew for the character as it is now. What lies behind the player
--- stays untouched, so no progress gets lost.
---@param route GFRoute
---@return boolean hasChanged
function Routes.Replan(route)
    local facts = Adapter.Facts()
    -- In a group nobody loses quests the others still need.
    local lowest = route.share and Routes.LowestLevel()
    if lowest and lowest < facts.level then
        facts.level, facts.greenRange = lowest, 5 + math.floor(lowest / 10)
    end
    local activeId, uid = Adapter.Progress()
    ---@type GFPlanEntry[]
    local entries = {}
    ---@type table<number, boolean>
    local passed = {}
    local lastPassed = 0
    if activeId == route.id and uid then
        for i, entry in ipairs(route.entries) do
            if entry.step.uid == uid then
                for k = 1, i do
                    entries[k] = route.entries[k]
                    passed[route.entries[k].step.uid] = true
                end
                break
            end
        end
        for i, step in ipairs(route.steps) do
            if passed[step.uid] then
                lastPassed = i
            end
        end
    end
    local before = {}
    for i, entry in ipairs(route.entries) do
        before[i] = entry.step.uid
    end

    ---@type GFStep[]
    local ahead = {}
    for i = lastPassed + 1, #route.steps do
        ahead[#ahead + 1] = route.steps[i]
    end
    facts.IsPlanned = function(id) return tContains(route.quests, id) end
    local plan = Planner.Plan(ahead, route.options, facts)
    local first = #entries
    for _, entry in ipairs(plan.entries) do
        entries[#entries + 1] = entry
    end
    for _, id in ipairs(route.quests) do
        addQuest(route, entries, facts, first, id)
    end
    for _, area in ipairs(route.dungeons) do
        addDungeon(route, entries, facts, first, area)
    end
    -- Prerequisites of own quests are back in, even if the guide's steps for them are not.
    ---@type table<number, boolean>
    local isOwn = {}
    for _, entry in ipairs(entries) do
        for _, id in ipairs(entry.step.own and entry.step.accepts or {}) do
            isOwn[id] = true
        end
    end
    -- What was left out on the way so far stays known.
    ---@type GFOmitted[]
    local omitted = {}
    if lastPassed > 0 then
        ---@type table<number, boolean>
        local isBehind = {}
        for i = 1, lastPassed do
            isBehind[route.steps[i].uid] = not passed[route.steps[i].uid]
        end
        for _, item in ipairs(route.omitted or {}) do
            if isBehind[item.step.uid] then
                omitted[#omitted + 1] = item
            end
        end
    end
    for _, item in ipairs(plan.omitted) do
        omitted[#omitted + 1] = item
    end
    route.entries, route.dropped, route.omitted = entries, {}, omitted
    for _, item in ipairs(plan.dropped) do
        if not isOwn[item.id] then
            route.dropped[#route.dropped + 1] = item
        end
    end

    local hasChanged = #before ~= #entries
    for i, entry in ipairs(entries) do
        hasChanged = hasChanged or before[i] ~= entry.step.uid
    end
    return hasChanged
end

---@param name string
---@return string
local function freeName(name)
    local base = strtrim((name:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("[|;\\]", " ")))
    local candidate, number = base, 1
    local function isTaken()
        for _, route in pairs(Routes.list) do
            if route.name == candidate then
                return true
            end
        end
        return false
    end
    while isTaken() do
        number = number + 1
        candidate = base .. " " .. number
    end
    return candidate
end

---@param ref GFGuideRef|nil
---@return GFRoute|nil  the route a guide of RestedXP's list belongs to
function Routes.Of(ref)
    for _, route in pairs(Routes.list) do
        if ref and Adapter.RefOf(route, 1).group == ref.group then
            return route
        end
    end
    return nil
end

--- Addons that routes are taken over from: first part of the origin -> name to show.
---@type table<string, string>
Routes.origins = {}

--- Name of the addon that has put a guide together, nil for own ones.
---@param ref GFGuideRef|nil
---@return string|nil
function Routes.OriginName(ref)
    local source = ref and Sources.Get(ref.sourceId)
    if source and source.isForeign then
        return source.title
    end
    local route = ref and Routes.Of(ref)
    local kind = route and route.origin and route.origin:match("^[^:]+")
    return kind and (Routes.origins[kind] or kind) or nil
end

--- Whether another addon has put a guide together.
---@param ref GFGuideRef|nil
---@return boolean
function Routes.IsForeign(ref)
    local source = ref and Sources.Get(ref.sourceId)
    if source and source.isForeign then
        return true
    end
    local route = ref and Routes.Of(ref)
    return route ~= nil and route.origin ~= nil
end

--- A route to edit. The original stays as it is until the copy is saved.
---@param route GFRoute
---@return GFRoute
function Routes.Copy(route)
    return ns.Graph.Copy(route)
end

--- Level of the weakest in the group, set by Routes/Party.lua.
---@return number|nil
function Routes.LowestLevel()
    return nil
end

---@param share string
---@return GFRoute|nil
function Routes.OfShare(share)
    for _, route in pairs(Routes.list) do
        if route.share == share then
            return route
        end
    end
    return nil
end

local routeNumber = 0

--- An empty route.
---@param name string
---@return GFRoute
function Routes.New(name)
    routeNumber = routeNumber + 1
    return {
        id = ("r%d-%d"):format(time(), routeNumber), name = freeName(name), version = 1, isDraft = true,
        chapterNames = {}, steps = {}, quests = {}, dungeons = {}, ownSteps = {}, entries = {}, dropped = {},
        options = { cut = "grey", dungeons = Adapter.ChosenDungeons(), keep = {}, drop = {} },
        nextUid = 1,
    }
end

--- A route of ready steps that another addon has put in order. A second one for the same
--- purpose takes the place of the first.
---@param origin string
---@param name string
---@param chapterName string
---@param own GFOwnStep[]
---@return GFRoute
function Routes.FromSteps(origin, name, chapterName, own)
    ---@type GFRoute|nil
    local route
    for _, each in pairs(Routes.list) do
        route = each.origin == origin and each or route
    end
    route = route or Routes.New(name)
    route.origin, route.chapterNames = origin, { chapterName }
    route.steps, route.entries, route.omitted = Adapter.MakeSteps(own, route.nextUid), {}, nil
    route.nextUid = route.nextUid + #route.steps
    -- The other addon has already decided what is worth doing.
    route.options.cut = "none"
    for _, step in ipairs(route.steps) do
        step.level = UnitLevel("player")
        for _, id in ipairs(step.accepts) do
            route.options.keep[id] = true
        end
    end
    Routes.Replan(route)
    return route
end

local createToken = 0

--- Takes over a guide and everything that follows it, one chapter per frame. If the
--- guide is running, the route starts at the current step.
---@param ref GFGuideRef
---@param onProgress fun(chapter: number)
---@param onDone fun(route: GFRoute|nil, err: string|nil)
function Routes.Create(ref, onProgress, onDone)
    createToken = createToken + 1
    local token = createToken
    local source = Sources.Get(ref.sourceId)
    local route = Routes.New(ref.name)
    ---@type table<string, boolean>
    local seen = {}

    ---@param current GFGuideRef
    local function readNext(current)
        if token ~= createToken then
            return
        end
        seen[current.id] = true
        local number = #route.chapterNames + 1
        onProgress(number)
        local chapter, err = Adapter.ReadChapter(current, number, route.nextUid)
        if not chapter then
            if number == 1 then
                onDone(nil, err)
                return
            end
            say(ns.L.READ_FAILED:format(tostring(err)))
        else
            route.chapterNames[number] = chapter.name
            route.nextUid = route.nextUid + #chapter.steps
            local start = number == 1 and Adapter.CurrentStep(current, chapter) or 1
            for i = start, #chapter.steps do
                route.steps[#route.steps + 1] = chapter.steps[i]
            end
            local following = source and source.GetNext(current)
            if following and not seen[following.id] and number < MAX_CHAPTERS then
                C_Timer.After(0, function() readNext(following) end)
                return
            end
        end
        Routes.Replan(route)
        onDone(route, nil)
    end
    C_Timer.After(0, function() readNext(ref) end)
end

--- Stops reading guides for a new route.
function Routes.CancelCreate()
    createToken = createToken + 1
end

--- Tags of dungeons the guides of the route have steps for.
---@param route GFRoute
---@return string[]
function Routes.GuideDungeons(route)
    local seen, tags = {}, {}
    for _, step in ipairs(route.steps) do
        if step.dungeon and not seen[step.dungeon] then
            seen[step.dungeon] = true
            tags[#tags + 1] = step.dungeon
        end
    end
    return tags
end

--- Whether the guides of the route mark quests that need others.
---@param route GFRoute
---@return boolean
function Routes.HasGroupQuests(route)
    for _, step in ipairs(route.steps) do
        for _, reason in pairs(step.extras or {}) do
            if reason == "group" then
                return true
            end
        end
    end
    return false
end

--- Dungeons worth adding: not in the guides, right for the levels of the route.
---@param route GFRoute
---@return GFInstance[]
function Routes.OtherDungeons(route)
    ---@type table<string, boolean>
    local known = {}
    for _, tag in ipairs(Routes.GuideDungeons(route)) do
        known[tag] = true
    end
    for _, chapter in ipairs(Adapter.Preview(route)) do
        for _, name in ipairs(chapter.dungeons) do
            known[name] = true
        end
    end
    local level = UnitLevel("player")
    local last = route.steps[#route.steps]
    local highest = math.max(level, last and last.level or level)
    ---@type GFInstance[]
    local found = {}
    for _, dungeon in ipairs(QuestData.Dungeons()) do
        local isOwn = tContains(route.dungeons, dungeon.area)
        if isOwn or (not known[dungeon.tag] and not known[dungeon.name]
            and dungeon.level >= level - DUNGEON_LEVEL_ROOM and dungeon.level <= highest + DUNGEON_LEVEL_ROOM) then
            found[#found + 1] = dungeon
        end
    end
    return found
end

---@param list number[]
---@param value number
local function remove(list, value)
    for i = #list, 1, -1 do
        if list[i] == value then
            table.remove(list, i)
        end
    end
end

--- The steps of an own dungeon are made anew at the next planning.
---@param route GFRoute
---@param area number
local function forgetDungeonSteps(route, area)
    for _, part in ipairs({ "run", "before", "after" }) do
        route.ownSteps["dungeon" .. area .. part] = nil
    end
end

--- Whether a quest is somewhere among the prerequisites of another one.
---@param id number
---@param needed number
---@param seen table<number, boolean>
---@return boolean
local function dependsOn(id, needed, seen)
    if seen[id] then
        return false
    end
    seen[id] = true
    for _, group in ipairs(QuestData.Prerequisites(id)) do
        for _, previous in ipairs(group) do
            if previous == needed or dependsOn(previous, needed, seen) then
                return true
            end
        end
    end
    return false
end

---@param route GFRoute
---@param area number
---@param isWanted boolean
function Routes.SetDungeon(route, area, isWanted)
    remove(route.dungeons, area)
    if isWanted then
        route.dungeons[#route.dungeons + 1] = area
    end
    forgetDungeonSteps(route, area)
    Routes.Replan(route)
end

--- Adds a quest. Quests the guides know are simply kept, others get steps of their own.
---@param route GFRoute
---@param id number
function Routes.AddQuest(route, id)
    route.options.drop[id] = nil
    if guideQuests(route)[id] then
        route.options.keep[id] = true
    elseif not tContains(route.quests, id) then
        route.quests[#route.quests + 1] = id
    end
    Routes.Replan(route)
end

---@param route GFRoute
---@param id number
function Routes.RemoveQuest(route, id)
    if tContains(route.quests, id) then
        remove(route.quests, id)
        Routes.Replan(route)
        return
    end
    if route.options.keep[id] then
        -- Without the wish to keep it, the settings may already leave it out.
        route.options.keep[id] = nil
        Routes.Replan(route)
        if not Routes.QuestsIn(route)[id] then
            return
        end
    end
    route.options.drop[id] = true
    Routes.Replan(route)
    if Routes.QuestsIn(route)[id] then
        -- Own quests or dungeons brought it along: what needs it goes with it.
        for i = #route.quests, 1, -1 do
            if dependsOn(route.quests[i], id, {}) then
                table.remove(route.quests, i)
            end
        end
        for _, area in ipairs(route.dungeons) do
            forgetDungeonSteps(route, area)
        end
        Routes.Replan(route)
    end
end

--- Whether a quest is part of the finished route.
---@param route GFRoute
---@return table<number, boolean>
function Routes.QuestsIn(route)
    local inside = {}
    for _, entry in ipairs(route.entries) do
        for _, list in ipairs({ entry.step.accepts, entry.step.turnins }) do
            for _, id in ipairs(list) do
                inside[id] = inside[id] or not (entry.without and entry.without[id]) or nil
            end
        end
    end
    return inside
end

--- Quests that belong to steps of the finished route.
---@param route GFRoute
---@param uids table<number, boolean>
---@return number[]
function Routes.QuestsAt(route, uids)
    ---@type number[]
    local quests = {}
    local inside = Routes.QuestsIn(route)
    for _, entry in ipairs(route.entries) do
        if uids[entry.step.uid] then
            for _, list in ipairs({ entry.step.accepts, entry.step.completes, entry.step.turnins }) do
                for _, id in ipairs(list) do
                    if inside[id] and not tContains(quests, id) then
                        quests[#quests + 1] = id
                    end
                end
            end
        end
    end
    return quests
end

--- Quests the player asked for: own ones and those kept against the settings.
---@param route GFRoute
---@return number[]
function Routes.Wanted(route)
    ---@type number[]
    local wanted = {}
    for _, id in ipairs(route.quests) do
        wanted[#wanted + 1] = id
    end
    for id in pairs(route.options.keep) do
        if not tContains(wanted, id) then
            wanted[#wanted + 1] = id
        end
    end
    table.sort(wanted)
    return wanted
end

--- Stores the route encrypted and hands it to RestedXP.
---@param route GFRoute
---@return boolean
---@return string|nil err
function Routes.Save(route)
    local isDraft = route.isDraft
    route.isDraft = nil
    route.version = route.version + 1
    local data = Vault.Lock(route, Adapter.StoreOptions())
    if not data then
        route.isDraft = isDraft
        return false, ns.L.NO_ACCOUNT
    end
    store().list[route.id] = { data = data }
    Routes.list[route.id] = route
    if not Adapter.Register(route) then
        return false, ns.L.SOURCE_MISSING
    end
    return true, nil
end

--- Brings a stored route back.
---@param id string
---@return GFRoute|nil
---@return "offline"|"account"|"damaged"|nil problem
function Routes.Load(id)
    local record = store().list[id]
    if not record then
        return nil, "damaged"
    end
    return Vault.Open(record.data, Adapter.StoreOptions())
end

---@param route GFRoute
function Routes.Delete(route)
    if Adapter.Progress() == route.id then
        Adapter.Stop()
    end
    Adapter.Unregister(route)
    Routes.list[route.id] = nil
    store().list[route.id] = nil
    if store().completed then
        store().completed[route.id] = nil
    end
    if store().active == route.id then
        store().active = nil
    end
end

--- Saves and starts a route, at the step the player already reached if there is one.
---@param route GFRoute
---@return boolean
---@return string|nil err
function Routes.Start(route)
    if InCombatLockdown() then
        return false, ns.L.IN_COMBAT
    elseif #route.entries == 0 then
        return false, ns.L.ROUTE_EMPTY
    end
    local activeId, uid = Adapter.Progress()
    local ok, err = Routes.Save(route)
    if not ok then
        return false, err
    end
    ok, err = Adapter.Activate(route, activeId == route.id and uid or nil)
    if ok then
        Sources.Lead(Adapter.RefOf(route, 1).sourceId)
    end
    return ok, err
end

--- Adapts the running route after a level up.
local function adaptRunning()
    local id = Adapter.Progress()
    local route = id and Routes.list[id]
    if not route or InCombatLockdown() then
        return
    end
    local before = {}
    for _, item in ipairs(route.dropped) do
        before[item.id] = true
    end
    if not Routes.Replan(route) then
        return
    end
    -- A guide of another addon may lead at the moment, which stays like that.
    local leader = GuideFusionRoutes.lead
    local ok, err = Routes.Start(route)
    GuideFusionRoutes.lead = leader
    if not ok then
        say(tostring(err))
        return
    end
    local count = 0
    for _, item in ipairs(route.dropped) do
        count = count + (before[item.id] and 0 or 1)
    end
    ns.Settings.PlaySound("adapted")
    say(count > 0 and ns.L.ROUTE_ADAPTED:format(count) or ns.L.ROUTE_UPDATED)
end

local isRestored, retries = false, 0

local function restore()
    if isRestored or #Sources.Available() == 0 then
        return
    end
    local pending = {}
    for id in pairs(store().list) do
        pending[#pending + 1] = id
    end
    if #pending == 0 then
        isRestored = true
        return
    end
    if not Vault.IsReady() then
        retries = retries + 1
        if retries <= MAX_RETRIES then
            C_Timer.After(RETRY_SECONDS, restore)
        else
            say(ns.L.NO_ACCOUNT)
        end
        return
    end
    isRestored = true
    table.sort(pending)
    for _, id in ipairs(pending) do
        local route, problem = Routes.Load(id)
        if route then
            Routes.list[id] = route
            Adapter.Register(route)
        else
            -- The stored text stays, it may belong to another account.
            say(problem == "account" and ns.L.OTHER_ACCOUNT or ns.L.ROUTE_DAMAGED)
        end
    end
    -- RestedXP starts its last guide by itself. Help out if ours came too late.
    local active, uid = store().active, store().uid
    C_Timer.After(RESTORE_CHECK_SECONDS, function()
        local route = active and Routes.list[active]
        if route and Adapter.Progress() ~= active and store().active == active and not InCombatLockdown() then
            Adapter.Activate(route, uid)
        end
    end)
end

local isAdaptPending = false

--- Adapts the running route soon, after a level up of the player or of someone in the group.
function Routes.AdaptSoon()
    isAdaptPending = true
    C_Timer.After(1, function() Routes.OnEvent("PLAYER_REGEN_ENABLED") end)
end

---@param event string
function Routes.OnEvent(event)
    if event == "PLAYER_LOGIN" then
        restore()
    elseif event == "PLAYER_LEVEL_UP" then
        Routes.AdaptSoon()
    elseif event == "PLAYER_REGEN_ENABLED" then
        if isAdaptPending and not InCombatLockdown() then
            isAdaptPending = false
            adaptRunning()
        end
    elseif event == "PLAYER_LOGOUT" and isRestored then
        store().active, store().uid = Adapter.Progress()
    end
end

local events = CreateFrame("Frame")
for _, event in ipairs({ "PLAYER_LOGIN", "PLAYER_LEVEL_UP", "PLAYER_REGEN_ENABLED", "PLAYER_LOGOUT" }) do
    events:RegisterEvent(event)
end
events:SetScript("OnEvent", function(_, event) Routes.OnEvent(event) end)
