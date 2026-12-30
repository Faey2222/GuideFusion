local _, ns = ...

local L, Adapter, Sources, DungeonIndex, Routes = ns.L, ns.RouteAdapter, ns.Sources, ns.DungeonIndex, ns.Routes

-- What the loaded guides know about single quests: which ones are worth the time, which need
-- a group, and how to do them. A guide planned from scratch prefers these quests and takes
-- over the steps for them, with their advice.
---@class GFLoreModule
local Lore = {}
ns.Lore = Lore

---@class GFLore
---@field quests table<number, boolean>  quests the guides do
---@field group table<number, boolean>   those they only do in a group
---@field levels table<number, boolean>  levels the guides deal with
---@field steps table<string, GFStep[]>  what is done with which quests -> steps for it
---@field sources table<GFStep[], GFGuideRef>  guide those steps are from

-- Guides may begin a little below the character.
local BELOW = 3

--- Whether a step is meant for the way the character plays.
---@param step GFStep
---@param withGroup boolean
---@return boolean
function Lore.Suits(step, withGroup)
    return not (withGroup and step.isSolo or not withGroup and step.isGroup)
end

---@param kind "accept"|"complete"|"turnin"
---@param quests number[]
---@return string
local function keyOf(kind, quests)
    local ids, seen = {}, {}
    for _, id in ipairs(quests) do
        if not seen[id] then
            seen[id] = true
            ids[#ids + 1] = id
        end
    end
    table.sort(ids)
    return kind .. table.concat(ids, ",")
end

--- What a step is about if it makes sense by itself, outside of its guide.
---@param step GFStep
---@return string|nil key
local function purposeOf(step)
    if step.after or step.isTravel or step.dungeon or step.dungeonSkip or step.grindTo or not step.wx then
        return nil
    end
    local a, c, t = #step.accepts, #step.completes, #step.turnins
    if (a > 0 and 1 or 0) + (c > 0 and 1 or 0) + (t > 0 and 1 or 0) ~= 1 then
        return nil
    end
    local quests = a > 0 and step.accepts or c > 0 and step.completes or step.turnins
    for _, condition in ipairs(step.conditions) do
        for _, id in ipairs(condition.quests) do
            if condition.isDone or not tContains(quests, id) then
                return nil
            end
        end
    end
    if c == 0 and step.hasDuty then
        return nil
    end
    local key = keyOf(a > 0 and "accept" or c > 0 and "complete" or "turnin", quests)
    return not (c > 0 and key:find(",", 1, true)) and key or nil
end

--- Objectives of a quest that a step deals with.
---@param step GFStep
---@param found table<number, boolean>
local function addObjectives(step, found)
    for _, element in ipairs(step.raw.elements or {}) do
        if element.tag == "complete" and type(element.obj) == "number" then
            found[element.obj] = true
        end
    end
end

--- Reads the guides between two levels. Has to run in a coroutine.
---@param level number
---@param target number
---@param withGroup boolean
---@param pause fun(done: number, total: number)
---@param Allows (fun(ref: GFGuideRef): boolean)|nil  only these guides
---@return GFLore
function Lore.Read(level, target, withGroup, pause, Allows)
    ---@type GFLore
    local lore = { quests = {}, group = {}, levels = {}, steps = {}, sources = {} }
    ---@type { ref: GFGuideRef, low: number, high: number }[]
    local guides = {}
    for _, group in ipairs(DungeonIndex.Groups(Sources.GetBases())) do
        if not Routes.Of(group.refs[1]) then
            for _, ref in ipairs(group.refs) do
                local low, high = Adapter.Levels(ref)
                -- Guides for area damage choose their quests for something else.
                if low and high and high >= level - BELOW and low <= target and not (ref.name .. ref.group):find("AoE")
                    and (not Allows or Allows(ref)) then
                    guides[#guides + 1] = { ref = ref, low = low, high = high }
                end
            end
        end
    end
    ---@type table<number, boolean>
    local isLone = {}
    for i, guide in ipairs(guides) do
        pause(i, #guides)
        local chapter = Adapter.ReadChapter(guide.ref, 1, 1, true, true)
        ---@type table<string, GFStep[]>
        local own = {}
        for _, step in ipairs(chapter and chapter.steps or {}) do
            for _, id in ipairs(step.accepts) do
                if step.isGroup then
                    lore.group[id] = true
                else
                    isLone[id] = true
                end
                lore.quests[id] = true
            end
            local key = Lore.Suits(step, withGroup) and purposeOf(step)
            if key then
                own[key] = own[key] or {}
                table.insert(own[key], step)
            end
        end
        for key, steps in pairs(own) do
            lore.steps[key] = lore.steps[key] or steps
            lore.sources[steps] = guide.ref
        end
        for passed = chapter and guide.low or 1, chapter and guide.high or 0 do
            lore.levels[passed] = true
        end
    end
    for id in pairs(isLone) do
        lore.group[id] = nil
    end
    return lore
end

--- Steps of the guides for a planned task, free to use in another guide.
---@param lore GFLore
---@param task GFComposedTask
---@return GFStep[]|nil  nil if the guides have nothing that covers all of it
---@return GFGuideRef|nil source
---@return number[]|nil lines  of the source
function Lore.StepsFor(lore, task)
    if task.kind == "grind" then
        return nil
    end
    local quests = {}
    for i, quest in ipairs(task.quests) do
        quests[i] = quest.id
    end
    local known = lore.steps[keyOf(task.kind, quests)]
    if not known then
        return nil
    end
    if task.kind == "complete" then
        ---@type table<number, boolean>
        local found = {}
        for _, step in ipairs(known) do
            addObjectives(step, found)
        end
        for objective = 1, #task.quests[1].objectives do
            if not found[objective] then
                return nil
            end
        end
    end
    ---@type GFStep[], number[]
    local chosen, lines = {}, {}
    for i = 1, task.kind == "complete" and #known or 1 do
        chosen[i], lines[i] = known[i], known[i].line
    end
    return Lore.Free(chosen, task.level), lore.sources[known], lines
end

--- Copies of steps that make sense outside of their guide.
---@param chosen GFStep[]
---@param level number
---@return GFStep[]
function Lore.Free(chosen, level)
    ---@type GFStep[]
    local steps = {}
    for i, each in ipairs(chosen) do
        ---@type GFStep
        local step = ns.Graph.Copy(each)
        -- What ties it to its old neighbours has no meaning here.
        step.label, step.after, step.needsLabel = nil, nil, nil
        step.raw.label, step.raw.completewith, step.raw.requires = nil, nil, nil
        step.level = level
        steps[i] = step
    end
    return steps
end

--- Leaves only the steps for the way the character plays.
---@param chapter GFRouteChapter
---@param withGroup boolean
---@param start number|nil  a step whose new place is wanted, then in `chapter.kept`
function Lore.Keep(chapter, withGroup, start)
    ---@type GFStep[]
    local steps = {}
    chapter.kept = nil
    for i, step in ipairs(chapter.steps) do
        if Lore.Suits(step, withGroup) then
            steps[#steps + 1] = step
            chapter.kept = chapter.kept or start and i >= start and #steps or nil
        end
    end
    chapter.steps, chapter.kept = steps, chapter.kept or 1
end
