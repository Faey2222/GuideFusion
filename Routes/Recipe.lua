local _, ns = ...

local L, Adapter, QuestData, Lore, Routes = ns.L, ns.RouteAdapter, ns.QuestData, ns.Lore, ns.Routes

-- Puts a guide together out of chapters, and writes down how that was done: "guide X from step
-- 40 on, then quest 123, then ...". With this recipe others in the group make the same guide
-- out of their own copies of the guides. It names guides and quests by number and holds none
-- of their text, so nothing is passed on that a player does not have already.
---@class GFRecipeModule
local Recipe = {}
ns.Recipe = Recipe

---@class GFRecipeTask
---@field kind "accept"|"complete"|"turnin"|"grind"
---@field level number
---@field quests { id: number, isGroup: boolean|nil }[]
---@field first number|nil    objective to begin with
---@field guide string|nil    print of the guide whose steps are used
---@field lines number[]|nil  which ones

---@class GFRecipeChapter
---@field guide string|nil   print of a finished guide
---@field from number|nil    line it begins with, nil for the whole guide
---@field map number|nil     else: zone, 0 for fighting only
---@field low number|nil
---@field high number|nil
---@field tasks GFRecipeTask[]|nil

---@class GFRecipe
---@field share string
---@field level number        lowest of the group
---@field target number
---@field reach number
---@field cut string
---@field groupQuests boolean
---@field tags string[]       dungeons of the guides
---@field areas number[]      dungeons added
---@field keep number[]
---@field drop number[]
---@field quests number[]
---@field chapters GFRecipeChapter[]

local FORMAT = 1
local MAX_TEXT, MAX_CHAPTERS, MAX_TASKS = 400000, 120, 6000
-- Room for several steps of one task, so that every step has a number of its own.
local STEPS_PER_TASK = 8
---@type table<string, string>, table<string, string>
local LETTERS, KINDS = { accept = "a", complete = "c", turnin = "t", grind = "g" }, {}
for kind, letter in pairs(LETTERS) do
    KINDS[letter] = kind
end

---@class GFRouteBuilder
---@field route GFRoute
---@field facts GFFacts
---@field done table<number, boolean>  turned in by then
local Builder = {}
Builder.__index = Builder

---@param route GFRoute
---@param facts GFFacts
---@return GFRouteBuilder
function Recipe.Builder(route, facts)
    route.recipe = route.recipe or {}
    local self = setmetatable({ route = route, facts = facts }, Builder)
    self.done = setmetatable({}, { __index = function(known, id)
        local isDone = facts.IsDone(id)
        rawset(known, id, isDone)
        return isDone
    end })
    return self
end

---@param step GFStep
---@param options GFRouteOptions
---@return boolean
function Recipe.IsActive(step, options)
    return (not step.dungeon or options.dungeons[step.dungeon] == true)
        and not (step.dungeonSkip and options.dungeons[step.dungeonSkip])
end

---@private
---@param name string
---@param steps GFStep[]
---@param made GFRecipeChapter
function Builder:AddChapter(name, steps, made)
    local route = self.route
    local number = #route.chapterNames + 1
    route.chapterNames[number], route.recipe[number] = name, made
    for _, step in ipairs(steps) do
        step.uid, step.chapter = route.nextUid, number
        route.nextUid = route.nextUid + 1
        route.steps[#route.steps + 1] = step
    end
end

--- A finished guide from a certain step on.
---@param chapter GFRouteChapter
---@param print string|nil
---@param start number
---@return GFPathPoint|nil last
function Builder:AddGuide(chapter, print, start)
    ---@type GFStep[], table<number, boolean>
    local steps, turnedIn = {}, {}
    ---@type GFPathPoint|nil
    local last
    for k = start, #chapter.steps do
        local step = chapter.steps[k]
        -- Another guide may have the same quest: once is enough.
        for _, list in ipairs({ step.accepts, step.completes, step.turnins }) do
            for _, id in ipairs(list) do
                if rawget(self.done, id) and not self.facts.IsDone(id) then
                    step.settled = step.settled or {}
                    step.settled[id] = true
                end
            end
        end
        if Recipe.IsActive(step, self.route.options) then
            for _, id in ipairs(step.turnins) do
                turnedIn[id] = true
            end
            if step.wx then
                last = { wx = step.wx, wy = step.wy, instance = step.instance }
            end
        end
        steps[#steps + 1] = step
    end
    for id in pairs(turnedIn) do
        self.done[id] = true
    end
    local first = start > 1 and chapter.steps[start]
    self:AddChapter(chapter.name, steps, { guide = print, from = first and first.line or nil })
    return last
end

---@param map number
---@param low number
---@param high number
---@return string
local function chapterName(map, low, high)
    local range = low == high and low .. "-" .. low + 1 or low .. "-" .. high
    return range .. " " .. (map > 0 and ns.Geo.MapName(map) or L.IDEAL_GRIND)
end

--- Single quests in a zone.
---@param map number
---@param low number
---@param high number
---@param tasks GFRecipeTask[]
---@param own GFOwnStep[]     how to do each of them if no guide knows better
---@param StepsFor fun(index: number): GFStep[]|nil  steps of guides for a task
function Builder:AddTasks(map, low, high, tasks, own, StepsFor)
    ---@type GFStep[]
    local steps = {}
    for i, step in ipairs(Adapter.MakeSteps(own, 1)) do
        local task = tasks[i]
        step.level = task.level
        if task.kind == "turnin" then
            for _, quest in ipairs(task.quests) do
                self.done[quest.id] = true
            end
        end
        -- What the guides say about it is better than anything out of a database.
        for k, better in ipairs(StepsFor(i) or { step }) do
            better.line = i * STEPS_PER_TASK + math.min(k, STEPS_PER_TASK) - 1
            steps[#steps + 1] = better
        end
    end
    self:AddChapter(chapterName(map, low, high), steps, { map = map, low = low, high = high, tasks = tasks })
end

---@param quests { id: number, isGroup: boolean|nil }[]
---@return { id: number, name: string, objectives: number, isGroup: boolean|nil }[]
local function named(quests)
    local list = {}
    for i, quest in ipairs(quests) do
        list[i] = {
            id = quest.id, name = QuestData.Name(quest.id) or tostring(quest.id),
            objectives = #QuestData.Objectives(quest.id), isGroup = quest.isGroup,
        }
    end
    return list
end

--- What to do for a task, from the quest data.
---@param task GFRecipeTask
---@return GFOwnStep
function Recipe.OwnStep(task)
    ---@type GFOwnStep
    local step = { kind = task.kind, quests = named(task.quests), level = task.level }
    local id = task.quests[1] and task.quests[1].id
    if task.kind == "accept" then
        step.place = QuestData.Start(id)
    elseif task.kind == "turnin" then
        step.place = QuestData.Finish(id)
    elseif task.kind == "complete" then
        ---@type GFPlace[], string[]
        local places, creatures = {}, {}
        for i, objective in ipairs(QuestData.Objectives(id)) do
            local place = objective.place
            if place and place.map then
                table.insert(places, i == task.first and 1 or #places + 1, place)
                creatures[#creatures + 1] = place.isNpc and place.name or nil
            end
        end
        step.place, step.more, step.creatures = places[1], { select(2, unpack(places)) }, creatures
    end
    return step
end

--- Number of a new shared guide.
---@return string
function Recipe.NewShare()
    local seed = table.concat({ UnitGUID("player") or "", time(), GetTime(), math.random() }, "|")
    return (ns.Cipher.Sha256(seed):sub(1, 4):gsub(".", function(byte) return ("%02x"):format(byte:byte()) end))
end

---@param set table<any, boolean>
---@return any[]
local function sorted(set)
    local list = {}
    for key, isOn in pairs(set) do
        list[#list + 1] = isOn and key or nil
    end
    table.sort(list)
    return list
end

---@param route GFRoute  made for a group
---@return string|nil  nil if a part cannot be described
function Recipe.Write(route)
    ---@type table<string, number>, string[]
    local numbers, prints = {}, {}
    ---@param print string
    ---@return number
    local function numberOf(print)
        if not numbers[print] then
            prints[#prints + 1] = print
            numbers[print] = #prints
        end
        return numbers[print]
    end
    ---@type string[]
    local chapters = {}
    for i, chapter in ipairs(route.recipe or {}) do
        if chapter.tasks then
            ---@type string[]
            local tasks = {}
            for k, task in ipairs(chapter.tasks) do
                local ids = {}
                for n, quest in ipairs(task.quests) do
                    ids[n] = quest.id .. (quest.isGroup and "!" or "")
                end
                tasks[k] = LETTERS[task.kind] .. table.concat(ids, "+") .. "@" .. task.level
                    .. (task.first and "^" .. task.first or "")
                    .. (task.guide and ":" .. numberOf(task.guide) .. "/" .. table.concat(task.lines, "+") or "")
            end
            chapters[i] = ("t;%d;%d;%d;%s"):format(chapter.map, chapter.low, chapter.high, table.concat(tasks, " "))
        elseif chapter.guide then
            chapters[i] = ("g;%d;%d"):format(numberOf(chapter.guide), chapter.from or 0)
        else
            return nil
        end
    end
    local options = route.options
    if not route.share or #chapters == 0 then
        return nil
    end
    return table.concat({
        ("%d;%s;%d;%d;%d;%s;%d"):format(FORMAT, route.share, route.shareLevel, route.shareTarget, route.reach, options.cut,
            route.hasGroupQuests and 1 or 0),
        table.concat(sorted(options.dungeons), ","), table.concat(route.dungeons, ","),
        table.concat(sorted(options.keep), ","), table.concat(sorted(options.drop), ","), table.concat(route.quests, ","),
        table.concat(prints, ","), table.concat(chapters, "\n"),
    }, "\n")
end

---@param text string
---@param pattern string
---@return any[]
local function split(text, pattern)
    local list = {}
    for part in text:gmatch(pattern) do
        list[#list + 1] = tonumber(part) or part
    end
    return list
end

---@param text string
---@return string[]
local function words(text)
    local list = {}
    for part in text:gmatch("[^,]+") do
        list[#list + 1] = part
    end
    return list
end

---@param text string
---@param prints string[]
---@return GFRecipeTask|nil
local function readTask(text, prints)
    local letter, quests, level, rest = text:match("^(%a)([%d%+!]*)@(%d+)(.*)$")
    local kind = KINDS[letter]
    if not kind then
        return nil
    end
    ---@type GFRecipeTask
    local task = { kind = kind, level = tonumber(level) or 1, quests = {} }
    for id, mark in quests:gmatch("(%d+)(!?)") do
        task.quests[#task.quests + 1] = { id = tonumber(id) or 0, isGroup = mark == "!" or nil }
    end
    if (#task.quests == 0) ~= (kind == "grind") or kind == "complete" and #task.quests ~= 1 then
        return nil
    end
    task.first = tonumber(rest:match("^%^(%d+)"))
    local number, lines = rest:match(":(%d+)/([%d%+%-]+)$")
    if number then
        task.guide, task.lines = prints[tonumber(number)], split(lines, "[^%+]+")
        if not task.guide then
            return nil
        end
    end
    return task
end

--- Reads a recipe somebody sent. It may be anything, so everything is checked.
---@param text string
---@return GFRecipe|nil
---@return string[] prints  guides it needs
function Recipe.Read(text)
    if #text > MAX_TEXT then
        return nil, {}
    end
    ---@type string[]
    local lines = {}
    for line in (text .. "\n"):gmatch("(.-)\n") do
        lines[#lines + 1] = line
    end
    local format, share, level, target, reach, cut, group = (lines[1] or ""):match("^(%d+);(%x+);(%d+);(%d+);(%d+);(%a+);(%d)$")
    if tonumber(format) ~= FORMAT or #lines < 8 or #lines > MAX_CHAPTERS + 7 or tonumber(target) > ns.Composer.MAX_LEVEL then
        return nil, {}
    end
    local prints = words(lines[7])
    ---@type GFRecipe
    local recipe = {
        share = share, level = tonumber(level) or 1, target = tonumber(target) or 1, reach = tonumber(reach) or 1,
        cut = cut, groupQuests = group == "1",
        tags = words(lines[2]), areas = split(lines[3], "%d+"), keep = split(lines[4], "%d+"),
        drop = split(lines[5], "%d+"), quests = split(lines[6], "%d+"), chapters = {},
    }
    local count = 0
    for i = 8, #lines do
        local number, from = lines[i]:match("^g;(%d+);(%-?%d+)$")
        local map, low, high, tasks = lines[i]:match("^t;(%d+);(%d+);(%d+);(.+)$")
        if number and prints[tonumber(number)] then
            recipe.chapters[#recipe.chapters + 1] = { guide = prints[tonumber(number)], from = from ~= "0" and tonumber(from) or nil }
        elseif map then
            ---@type GFRecipeTask[]
            local list = {}
            for each in tasks:gmatch("%S+") do
                count = count + 1
                local task = count <= MAX_TASKS and readTask(each, prints)
                if not task then
                    return nil, {}
                end
                list[#list + 1] = task
            end
            recipe.chapters[#recipe.chapters + 1] = { map = tonumber(map), low = tonumber(low), high = tonumber(high), tasks = list }
        else
            return nil, {}
        end
    end
    return recipe, prints
end

--- Guides a recipe needs that this character does not have.
---@param prints string[]
---@return number
function Recipe.Missing(prints)
    local known, missing = Adapter.Prints(), 0
    for _, print in ipairs(prints) do
        missing = missing + (known[print] and 0 or 1)
    end
    return missing
end

---@param chapter GFRouteChapter
---@param from number|nil
---@return number index
local function startOf(chapter, from)
    if not from then
        return 1
    end
    ---@type number|nil
    local following
    for i = chapter.tips + 1, #chapter.steps do
        local line = chapter.steps[i].line
        if line == from then
            return i
        end
        following = following or line > from and i or nil
    end
    return following or 1
end

---@param list any[]
---@return table<any, boolean>
local function setOf(list)
    local set = {}
    for _, value in ipairs(list) do
        set[value] = true
    end
    return set
end

--- Makes the guide of a recipe from the guides of this character. Has to run in a coroutine.
---@param recipe GFRecipe
---@param pause fun(done: number, total: number)
---@return GFRoute|nil  nil if a guide is missing
function Recipe.Build(recipe, pause)
    local route = Routes.New(L.IDEAL_GROUP_NAME:format(recipe.level, recipe.target))
    route.isComposed, route.reach, route.share = true, recipe.reach, recipe.share
    route.shareLevel, route.shareTarget, route.hasGroupQuests = recipe.level, recipe.target, recipe.groupQuests
    route.options = {
        cut = recipe.cut == "none" and "none" or recipe.cut == "green" and "green" or "grey",
        dungeons = setOf(recipe.tags), keep = setOf(recipe.keep), drop = setOf(recipe.drop),
    }
    route.quests, route.dungeons = recipe.quests, recipe.areas
    local builder = Recipe.Builder(route, Adapter.Facts())
    local known = Adapter.Prints()
    ---@type table<string, GFRouteChapter>, table<string, table<number, GFStep>>
    local chapters, byLine = {}, {}

    ---@param print string
    ---@param isFresh boolean  its steps go into the route and are changed there
    ---@return GFRouteChapter|nil
    local function read(print, isFresh)
        if isFresh or not chapters[print] then
            local chapter = known[print] and Adapter.ReadChapter(known[print], 1, 1, true, not isFresh)
            if isFresh or not chapter then
                return chapter or nil
            end
            chapters[print], byLine[print] = chapter, {}
            for _, step in ipairs(chapter.steps) do
                byLine[print][step.line] = step
            end
        end
        return chapters[print]
    end

    for i, part in ipairs(recipe.chapters) do
        pause(i, #recipe.chapters)
        if part.tasks then
            ---@type GFOwnStep[]
            local own = {}
            for k, task in ipairs(part.tasks) do
                own[k] = Recipe.OwnStep(task)
            end
            builder:AddTasks(part.map, part.low, part.high, part.tasks, own, function(index)
                local task = part.tasks[index]
                if not (task.guide and read(task.guide, false)) then
                    return nil
                end
                ---@type GFStep[]
                local steps = {}
                for _, line in ipairs(task.lines) do
                    steps[#steps + 1] = byLine[task.guide][line]
                end
                -- Written for another class: then the quest data have to do.
                return #steps == #task.lines and Lore.Free(steps, task.level) or nil
            end)
        else
            local chapter = read(part.guide, true)
            if not chapter then
                return nil
            end
            local start = startOf(chapter, part.from)
            Lore.Keep(chapter, recipe.groupQuests, start)
            builder:AddGuide(chapter, part.guide, part.from and chapter.kept or 1)
        end
    end
    Routes.Replan(route)
    return route
end
