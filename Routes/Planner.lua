local _, ns = ...

-- Decides which steps of a guide are still worth doing and where own steps fit in.
-- Pure logic without any game API; facts about the character are handed in.
---@class GFPlanner
local Planner = {}
ns.Planner = Planner

---@alias GFCut "none"|"grey"|"green"
---@alias GFDropReason "done"|"grey"|"green"|"manual"|"blocked"|"missing"|"optional"|"group"

---@class GFCondition
---@field isDone boolean   true: needs quests turned in, false: needs them in the log
---@field quests number[]  one of them is enough

---@class GFStep
---@field uid number                unique inside the route, survives everything
---@field chapter number
---@field level number              level a character has here if it follows the guide
---@field accepts number[]
---@field completes number[]
---@field turnins number[]
---@field conditions GFCondition[]
---@field extras table<number, "optional"|"group">|nil  quests the guide leaves to the player
---@field hasDuty boolean           does something besides quests: training, flight path ...
---@field isTravel boolean          flight, hearthstone ...
---@field grindTo number|nil        level to grind to
---@field label string|nil
---@field after string|nil          runs alongside the step with this label, or "next"
---@field needsLabel string|nil     hidden until the step with this label is done
---@field dungeon string|nil        only with this dungeon
---@field dungeonSkip string|nil    only without this dungeon
---@field isGroup boolean|nil      only for groups
---@field isSolo boolean|nil       only for lone players
---@field map number|nil
---@field wx number|nil
---@field wy number|nil
---@field instance number|nil
---@field own string|nil            key of the own quest or dungeon it belongs to
---@field sequence number|nil       own steps with the same number keep their order
---@field settled table<number, boolean>|nil  quests an earlier guide of the route deals with
---@field raw table                 private to the source

---@class GFPlanEntry
---@field step GFStep
---@field without table<number, boolean>|nil  quests to leave out of the step
---@field after string|nil
---@field label string|nil

---@class GFDropped
---@field id number
---@field reason GFDropReason

---@class GFRouteOptions
---@field cut GFCut
---@field dungeons table<string, boolean>
---@field keep table<number, boolean>
---@field drop table<number, boolean>
---@field groupQuests boolean|nil  also those the guide marks as too hard alone

---@class GFFacts
---@field level number                             of the character
---@field greenRange number                        levels below which a quest turns grey
---@field IsDone fun(id: number): boolean          turned in
---@field IsOnQuest fun(id: number): boolean       in the log
---@field IsPlanned fun(id: number): boolean       own steps of the route deal with it
---@field IsReady fun(id: number): boolean         in the log with all objectives done
---@field QuestLevel fun(id: number): number|nil
---@field Prerequisites fun(id: number): number[][]

---@alias GFOmitReason GFDropReason|"settled"|"dungeon"|"noDungeon"|"level"|"travel"|"way"

---@class GFOmitted
---@field step GFStep
---@field reason GFOmitReason
---@field quest number|nil  the quest that is the reason

---@class GFPlan
---@field entries GFPlanEntry[]
---@field omitted GFOmitted[]  steps left out, in the order of the guide
---@field dropped GFDropped[]

local GREEN_AT = 3
local OTHER_CONTINENT = 15000 -- yards
local LEVEL_TOLERANCE, LEVEL_PENALTY = 2, 500 -- levels, yards per level
local NEVER = 1e9

--- Colour group of a quest for a character.
---@param questLevel number
---@param facts GFFacts
---@return "grey"|"green"|nil  nil while it is worth its experience
function Planner.Worth(questLevel, facts)
    if questLevel < facts.level - facts.greenRange then
        return "grey"
    end
    return questLevel <= facts.level - GREEN_AT and "green" or nil
end

---@param step GFStep
---@param visit fun(id: number)
local function eachQuest(step, visit)
    for _, list in ipairs({ step.accepts, step.completes, step.turnins }) do
        for _, id in ipairs(list) do
            visit(id)
        end
    end
end

--- Quests that follow each other in the guide: turned in and accepted in one step.
--- Used where nothing better is known about prerequisites.
---@param steps GFStep[]
---@return table<number, number[]>
local function chainsOf(steps)
    ---@type table<number, number[]>
    local chains = {}
    for _, step in ipairs(steps) do
        for _, id in ipairs(step.accepts) do
            for _, previous in ipairs(step.turnins) do
                chains[id] = chains[id] or {}
                chains[id][#chains[id] + 1] = previous
            end
        end
    end
    return chains
end

--- Verdict on every quest of the steps.
---@param steps GFStep[]
---@param options GFRouteOptions
---@param facts GFFacts
---@return table<number, GFDropReason>  only quests to leave out
---@return number[] order               all quests in order of appearance
local function judgeQuests(steps, options, facts)
    ---@type table<number, number>
    local estimate = {}
    ---@type number[]
    local order = {}
    ---@type table<number, boolean>
    local isOffered = {}
    for _, step in ipairs(steps) do
        for _, id in ipairs(step.accepts) do
            isOffered[id] = true
        end
        eachQuest(step, function(id)
            if not estimate[id] then
                order[#order + 1] = id
                estimate[id] = step.level
            end
        end)
    end

    ---@type table<number, "optional"|"group">
    local extras = {}
    for _, step in ipairs(steps) do
        for id, reason in pairs(step.extras or {}) do
            extras[id] = not (reason == "group" and options.groupQuests) and reason or nil
        end
    end
    for _, step in ipairs(steps) do
        for _, id in ipairs(step.accepts) do
            if extras[id] == "optional" and not (step.extras and step.extras[id]) then
                extras[id] = nil -- another part of the guide insists on it
            end
        end
    end

    ---@type table<number, GFDropReason>
    local out = {}
    for _, id in ipairs(order) do
        if facts.IsDone(id) then
            out[id] = "done"
        elseif options.drop[id] then
            out[id] = "manual"
        elseif not options.keep[id] and not facts.IsReady(id) and options.cut ~= "none" then
            local worth = Planner.Worth(facts.QuestLevel(id) or estimate[id], facts)
            if worth == "grey" or worth == options.cut then
                out[id] = worth
            end
        end
    end

    local chains = chainsOf(steps)
    ---@param id number
    ---@return number[][]
    local function needs(id)
        local groups = facts.Prerequisites(id)
        if #groups == 0 and not facts.QuestLevel(id) then
            for _, previous in ipairs(chains[id] or {}) do
                groups[#groups + 1] = { previous }
            end
        end
        return groups
    end

    -- Whoever wants one of these quests wants those it needs as well.
    ---@param id number
    local function want(id)
        extras[id] = nil
        for _, group in ipairs(needs(id)) do
            ---@type number|nil
            local candidate
            local isMet = false
            for _, needed in ipairs(group) do
                isMet = isMet or facts.IsDone(needed) or isOffered[needed] and not extras[needed]
                candidate = candidate or extras[needed] and needed or nil
            end
            if not isMet and candidate then
                want(candidate)
            end
        end
    end
    for _, id in ipairs(order) do
        if options.keep[id] or facts.IsOnQuest(id) then
            want(id)
        end
    end

    -- Quests the character cannot get on this route: nobody offers them any more or a
    -- prerequisite is out of reach. That takes everything along that needs them.
    ---@type table<number, GFDropReason>
    local impossible = {}
    for _, id in ipairs(order) do
        if out[id] == "manual" then
            impossible[id] = "manual"
        elseif extras[id] and out[id] ~= "done" then
            out[id], impossible[id] = extras[id], extras[id]
        elseif not isOffered[id] and not options.keep[id] and not facts.IsOnQuest(id) and out[id] ~= "done" then
            impossible[id] = "missing"
        end
    end
    ---@param id number
    ---@return GFDropReason|nil
    local function obstacle(id)
        for _, group in ipairs(needs(id)) do
            ---@type GFDropReason|nil
            local reason = "missing"
            for _, needed in ipairs(group) do
                if facts.IsDone(needed) or facts.IsOnQuest(needed) or facts.IsPlanned(needed)
                    or (estimate[needed] and not impossible[needed]) then
                    reason = nil
                    break
                elseif impossible[needed] == "manual" or impossible[needed] == "blocked" or extras[needed] then
                    reason = "blocked"
                end
            end
            if reason then
                return reason
            end
        end
        return nil
    end
    local hasChanged = true
    while hasChanged do
        hasChanged = false
        for _, id in ipairs(order) do
            if not impossible[id] and out[id] ~= "done" and not options.keep[id] and not facts.IsOnQuest(id) then
                impossible[id] = obstacle(id)
                hasChanged = hasChanged or impossible[id] ~= nil
            end
        end
    end
    for id, reason in pairs(impossible) do
        out[id] = out[id] or reason
    end

    -- What stays keeps its prerequisites, even worthless ones.
    ---@param id number
    local function keepNeeded(id)
        for _, group in ipairs(needs(id)) do
            ---@type number|nil
            local candidate
            local isMet = false
            for _, needed in ipairs(group) do
                isMet = isMet or out[needed] == "done" or facts.IsDone(needed)
                    or (estimate[needed] ~= nil and not out[needed])
                if (out[needed] == "grey" or out[needed] == "green") and not impossible[needed] then
                    candidate = candidate or needed
                end
            end
            if not isMet and candidate then
                out[candidate] = nil
                keepNeeded(candidate)
            end
        end
    end
    for _, id in ipairs(order) do
        if not out[id] then
            keepNeeded(id)
        end
    end
    return out, order
end

---@param step GFStep
---@param out table<number, GFDropReason>
---@return number|nil quest  one that is needed but left out
local function failedCondition(step, out)
    for _, condition in ipairs(step.conditions) do
        local isPossible = false
        for _, id in ipairs(condition.quests) do
            isPossible = isPossible or not out[id] or (condition.isDone and out[id] == "done")
        end
        if not isPossible then
            return condition.quests[1]
        end
    end
    return nil
end

--- The quest that says most about why a step is left out: one that is done says least.
---@param step GFStep
---@param out table<number, GFDropReason>
---@return number|nil quest
---@return GFOmitReason|nil reason
local function blameOf(step, out)
    ---@type number|nil, GFOmitReason|nil
    local quest, reason
    eachQuest(step, function(id)
        local own = out[id] or step.settled and step.settled[id] and "settled" or nil
        if own and (not reason or reason == "done" and own ~= "done") then
            quest, reason = id, own
        end
    end)
    return quest, reason
end

--- Sorts out the steps that are not worth doing any more.
---@param all GFStep[]
---@param options GFRouteOptions
---@param facts GFFacts
---@return GFPlan
function Planner.Plan(all, options, facts)
    ---@type GFStep[]
    local steps = {}
    ---@type table<GFStep, GFOmitted>
    local why = {}
    for _, step in ipairs(all) do
        if step.dungeon and not options.dungeons[step.dungeon] then
            why[step] = { step = step, reason = "dungeon" }
        elseif step.dungeonSkip and options.dungeons[step.dungeonSkip] then
            why[step] = { step = step, reason = "noDungeon" }
        end
        if (not step.dungeon or options.dungeons[step.dungeon])
            and not (step.dungeonSkip and options.dungeons[step.dungeonSkip]) then
            steps[#steps + 1] = step
        end
    end
    local out, order = judgeQuests(steps, options, facts)

    ---@type table<number, table<string, number>>  chapter -> label -> index
    local labels = {}
    for i, step in ipairs(steps) do
        labels[step.chapter] = labels[step.chapter] or {}
        if step.label then
            labels[step.chapter][step.label] = i
        end
    end

    -- true: stays, false: goes, nil: only leads to another step
    ---@type table<number, boolean|nil>
    local stays = {}
    ---@type table<number, table<number, boolean>>
    local without = {}
    for i, step in ipairs(steps) do
        local total, left = 0, 0
        eachQuest(step, function(id)
            total = total + 1
            if out[id] or step.settled and step.settled[id] then
                without[i] = without[i] or {}
                without[i][id] = true
            else
                left = left + 1
            end
        end)
        local failed = failedCondition(step, out)
        if failed then
            stays[i] = false
            why[step] = { step = step, reason = out[failed] or "missing", quest = failed }
        elseif step.grindTo and step.grindTo <= facts.level and left == 0 then
            stays[i] = false
            why[step] = { step = step, reason = "level" }
        elseif total > 0 then
            stays[i] = left > 0 or step.hasDuty or step.isTravel
        elseif step.hasDuty or step.isTravel then
            stays[i] = true
        end
    end

    -- Steps that only lead somewhere share the fate of the step they lead to.
    ---@param i number
    ---@return number|nil
    local function targetOf(i)
        local step = steps[i]
        if step.after and step.after ~= "next" then
            return labels[step.chapter][step.after]
        end
        return steps[i + 1] and steps[i + 1].chapter == step.chapter and i + 1 or nil
    end
    for i = #steps, 1, -1 do
        if stays[i] == nil then
            local target, seen = targetOf(i), 0
            while target and stays[target] == nil and seen < #steps do
                target, seen = targetOf(target), seen + 1
            end
            stays[i] = not target or stays[target] == true
        end
    end

    -- A journey to a place where nothing is left to do is pointless, and so is the way back.
    ---@type number|nil
    local lastMap
    for i, step in ipairs(steps) do
        if stays[i] and step.isTravel then
            local hasGoal, hasGap, nextMap = false, false, nil
            for k = i + 1, #steps do
                if stays[k] and not steps[k].isTravel then
                    hasGoal, nextMap = true, steps[k].map
                    break
                elseif steps[k].isTravel and stays[k] then
                    break
                end
                hasGap = hasGap or not stays[k]
            end
            local wasGap = i > 1 and stays[i - 1] == false
            local leavesQuest = false
            eachQuest(step, function(id) leavesQuest = leavesQuest or not out[id] end)
            if not leavesQuest and ((hasGap and not hasGoal)
                or (wasGap and hasGoal and nextMap ~= nil and nextMap == lastMap)) then
                stays[i] = false
                why[step] = { step = step, reason = "travel" }
            end
        end
        if stays[i] and not step.isTravel and step.map then
            lastMap = step.map
        end
    end

    -- A chapter without any quest or duty left disappears as a whole.
    ---@type table<number, boolean>
    local hasPurpose = {}
    for i, step in ipairs(steps) do
        if stays[i] and (step.hasDuty or #step.accepts + #step.completes + #step.turnins > 0) then
            hasPurpose[step.chapter] = true
        end
    end

    ---@type GFPlanEntry[]
    local entries = {}
    for i, step in ipairs(steps) do
        if stays[i] and hasPurpose[step.chapter] then
            ---@type GFPlanEntry
            local entry = { step = step, without = without[i], after = step.after, label = step.label }
            local target = step.after and step.after ~= "next" and labels[step.chapter][step.after]
            if target and not stays[target] then
                -- The step it ran alongside is gone: hold on to the next one that stays.
                entry.after = nil
                if #step.accepts + #step.turnins == 0 then
                    for k = target + 1, #steps do
                        if steps[k].chapter ~= step.chapter then
                            break
                        elseif stays[k] and not steps[k].after then
                            steps[k].label = steps[k].label or ("gf" .. steps[k].uid)
                            entry.after = steps[k].label
                            break
                        end
                    end
                end
            end
            entries[#entries + 1] = entry
        end
    end
    for _, entry in ipairs(entries) do
        entry.label = entry.step.label
    end

    ---@type table<GFStep, boolean>
    local isIn = {}
    for _, entry in ipairs(entries) do
        isIn[entry.step] = true
    end
    ---@type GFOmitted[]
    local omitted = {}
    for _, step in ipairs(all) do
        if not isIn[step] then
            local quest, reason = blameOf(step, out)
            omitted[#omitted + 1] = why[step] or { step = step, reason = reason or "way", quest = quest }
        end
    end

    ---@type GFDropped[]
    local dropped = {}
    for _, id in ipairs(order) do
        if out[id] and out[id] ~= "done" and not facts.IsPlanned(id) then
            dropped[#dropped + 1] = { id = id, reason = out[id] }
        end
    end
    return { entries = entries, dropped = dropped, omitted = omitted }
end

---@param a GFStep|nil
---@param b GFStep|nil
---@return number yards
local function distance(a, b)
    if not (a and b and a.wx and b.wx) then
        return 0
    end
    if a.instance ~= b.instance then
        return OTHER_CONTINENT
    end
    return math.sqrt((a.wx - b.wx) ^ 2 + (a.wy - b.wy) ^ 2)
end

---@class GFPlaceLimits
---@field from number            first allowed gap: 0 is before the first entry
---@field to number              last allowed gap
---@field minLevel number        do not place where the character is lower
---@field level number           level the steps are meant for
---@field playerLevel number

--- Inserts steps in their order where they cost the least detour.
---@param entries GFPlanEntry[]
---@param items GFStep[]
---@param limits GFPlaceLimits
---@return number first  index of the first inserted entry
---@return number last   index of the last inserted entry
function Planner.Insert(entries, items, limits)
    local count = #entries
    ---@type table<number, GFStep|nil>, table<number, GFStep|nil>
    local before, behind = {}, {}
    local known
    for i = 0, count do
        local step = i > 0 and entries[i].step
        if step and step.wx then
            known = step
        end
        before[i] = known
    end
    known = nil
    for i = count, 0, -1 do
        behind[i] = known
        if i > 0 and entries[i].step.wx then
            known = entries[i].step
        end
    end

    local from, to = math.max(0, limits.from), math.min(count, limits.to)
    ---@type table<number, number>
    local gapCost = {}
    for gap = from, to do
        local entry = gap > 0 and entries[gap] or nil
        local level = math.max(limits.playerLevel, entry and entry.step.level or 0)
        local step = entry and entry.step
        local leadsOn = step and gap < to and (entry.after ~= nil
            or #step.accepts + #step.completes + #step.turnins == 0 and not step.hasDuty)
        if leadsOn or (level < limits.minLevel and gap < to) then
            gapCost[gap] = NEVER
        else
            gapCost[gap] = math.max(0, math.abs(level - limits.level) - LEVEL_TOLERANCE) * LEVEL_PENALTY
        end
    end

    -- best[k][gap]: cheapest way to place items 1..k with item k at this gap or earlier
    ---@type table<number, table<number, number>>
    local choice = {}
    ---@type table<number, number>
    local previous = {}
    for gap = from, to do
        previous[gap] = 0
    end
    for k, item in ipairs(items) do
        ---@type table<number, number>
        local current = {}
        choice[k] = {}
        local best, bestGap = math.huge, to
        for gap = from, to do
            local detour = distance(before[gap], item) + distance(item, behind[gap])
                - distance(before[gap], behind[gap])
            local cost = previous[gap] + gapCost[gap] + (item.wx and detour or 0)
            if cost < best then
                best, bestGap = cost, gap
            end
            current[gap], choice[k][gap] = best, bestGap
        end
        previous = current
    end

    ---@type number[]
    local gaps = {}
    local gap = to
    for k = #items, 1, -1 do
        gap = choice[k][gap]
        gaps[k] = gap
    end
    for k = #items, 1, -1 do
        local neighbour = entries[gaps[k]] or entries[gaps[k] + 1]
        items[k].chapter = neighbour and neighbour.step.chapter or 1
        items[k].level = neighbour and neighbour.step.level or limits.level
        table.insert(entries, gaps[k] + 1, { step = items[k] })
    end
    return gaps[1] + 1, gaps[#items] + #items
end
