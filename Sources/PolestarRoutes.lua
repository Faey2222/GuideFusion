local _, ns = ...

local Polestar, Adapter, QuestData = ns.Polestar, ns.RouteAdapter, ns.QuestData
local Access = Polestar.Access

-- Second half of the Polestar adapter: turns the steps of its guides into steps of an own
-- route, so a dynamic guide can build on them like on those of RestedXP. Only what the route
-- needs is taken, and it stays on this computer like everything else in a route.

-- Steps of one step of Polestar get numbers of their own. They are the same for every class.
local LINES_PER_STEP = 64
local SAME_AREA_YARDS = 100
local PRINT_MARK = "Polestar"

---@type table<string, "accept"|"complete"|"turnin">  what the goals of a guide are about
local WORK = {
    accept = "accept", turnin = "turnin", complete = "complete", kill = "complete", collect = "complete",
    use = "complete", interact = "complete", talk = "complete",
}
-- Conditions a step of a route can have as well.
---@type table<string, string>
local CONDITIONS = { onquest = "isOnQuest", complete = "isQuestComplete", turnedin = "isQuestTurnedIn" }
-- Only the running guide knows whether these are met: such steps are ways and detours.
---@type table<string, boolean>
local MOMENTARY = { zone = true, subzone = true, way = true, taxi = true, bound = true, buff = true, has = true, rep = true }

--- Short name of a dungeon, or its full name if GuideFusion does not plan it.
---@param name any
---@return string|nil
local function dungeonTag(name)
    local area = Access.DUNGEONS[name]
    return area and QuestData.DungeonTag(area) or type(name) == "string" and name or nil
end

---@class GFPolestarNeeds
---@field conditions { tag: string, quests: number[] }[]
---@field dungeon string|nil
---@field dungeonSkip string|nil
---@field isGroup boolean|nil
---@field isSolo boolean|nil

---@param step table
---@return GFPolestarNeeds|nil  nil if it cannot be planned
local function needsOf(step)
    ---@type GFPolestarNeeds
    local needs = { conditions = {} }
    for _, condition in ipairs(Access.Each(step.when)) do
        local kind, isNot = condition.k, condition.neg
        if MOMENTARY[kind] then
            if not isNot then
                return nil
            end
        elseif kind == "dungeon" then
            needs[isNot and "dungeonSkip" or "dungeon"] = dungeonTag(condition.name)
        elseif kind == "group" then
            needs[isNot and "isSolo" or "isGroup"] = true
        elseif kind == "skill" then
            if not isNot and (Access.Ask("Compat", "GetSkillRank", condition.skillLine or condition.name) or 0) < (condition.n or 1) then
                return nil
            end
        elseif CONDITIONS[kind] and not isNot then
            local quests = type(condition.q) == "table" and condition.q or { condition.q }
            needs.conditions[#needs.conditions + 1] = { tag = CONDITIONS[kind], quests = quests }
        end
    end
    return needs
end

---@param goal table
---@return GFPlace|nil
---@return GFPathPoint|nil
local function placeOf(goal, who)
    local spot = Access.PlaceOf(goal, who, nil)
    local point, x, y = Access.Locate(spot)
    if not (point and x and y) then
        return nil, nil
    end
    local name = goal.npcName or goal.objName or goal.text or goal.location or ""
    return { name = Access.Clean(name), map = spot.map, x = x * 100, y = y * 100, isNpc = goal.npcName ~= nil }, point
end

--- Polestar has English names, the game wants those of the player's language.
---@param goal table
---@return table
local function localized(goal)
    ---@type table<string, string|nil>
    local names = {
        npcName = goal.npc and QuestData.NameOf("Npc", goal.npc), objName = goal.object and QuestData.NameOf("Object", goal.object),
        itemName = goal.item and QuestData.NameOf("Item", goal.item), target = goal.t == "kill" and goal.npc and QuestData.NameOf("Npc", goal.npc) or nil,
    }
    return setmetatable(names, { __index = goal })
end

--- Whether the character has the profession a quest asks for.
---@param goal table
---@return boolean
local function hasProfession(goal)
    return not goal.profLine or (Access.Ask("Compat", "GetSkillRank", goal.profLine) or 0) >= (goal.profRank or 1)
end

--- Quests a guide leaves to the player: those it only suggests, and those that need others.
---@param steps table[]
---@param who table
---@param sure table<number, boolean>
---@return table<number, "optional"|"group">
local function extraQuests(steps, who, sure)
    ---@type table<number, "optional"|"group">
    local extras = {}
    for _, step in ipairs(steps) do
        local needs = needsOf(step)
        for _, goal in ipairs(needs and Access.Each(step.goals) or {}) do
            if goal.quest and Access.Ask("Guides", "Matches", goal.only, who) then
                local group = goal.group
                if needs and needs.isGroup or type(group) == "table" and group.kind ~= "dungeon" then
                    extras[goal.quest] = "group"
                elseif goal.t == "accept" and goal.optional and not sure[goal.quest] then
                    extras[goal.quest] = extras[goal.quest] or "optional"
                end
            end
        end
    end
    return extras
end

--- The trainer of the character's class in the zone the guide is in.
---@param goal table
---@param who table
---@return table|nil
local function trainerOf(goal, who)
    for _, candidate in ipairs(goal.class and Access.Each(goal.candidates) or {}) do
        if candidate.map == goal.zone and Access.Ask("Guides", "CandidateMatches", candidate, who) then
            return localized(candidate)
        end
    end
    return nil
end

--- Quests the character gets on the way whatever happens.
---@param steps table[]
---@param who table
---@return table<number, boolean>
local function sureQuests(steps, who)
    ---@type table<number, boolean>
    local sure = {}
    for _, step in ipairs(steps) do
        if not step.when and not step.via and Access.Ask("Guides", "Matches", step.only, who) then
            for _, goal in ipairs(Access.Each(step.goals)) do
                if goal.t == "accept" and not goal.optional and hasProfession(goal) and Access.Ask("Guides", "Matches", goal.only, who) then
                    sure[goal.quest] = true
                end
            end
        end
    end
    return sure
end

---@param goal table
---@return string[]
local function creaturesOf(goal)
    ---@type string[]
    local names = {}
    if goal.t == "kill" and goal.target then
        names[1] = Access.Clean(goal.target)
    end
    for _, npc in ipairs(goal.t == "collect" and Access.Each(goal.fromNpcs) or {}) do
        names[#names + 1] = npc.npc and QuestData.NameOf("Npc", npc.npc) or npc.npcName and Access.Clean(npc.npcName) or nil
    end
    return names
end

---@class GFPolestarStep: GFOwnStep
---@field needs GFPolestarNeeds
---@field at GFPathPoint|nil
---@field person any            who gives or takes the quests
---@field shown table<string, boolean>  lines it has already
---@field goal number           place among the goals of the step, the same for every class

---@param own GFPolestarStep
---@param list "texts"|"tips"
---@param text string|nil
local function say(own, list, text)
    text = text and Access.Clean(text) or ""
    for line in text:gmatch("[^\n]+") do
        line = strtrim(line)
        if line ~= "" and not own.shown[line] then
            own.shown[line] = true
            own[list] = own[list] or {}
            table.insert(own[list], line)
        end
    end
end

--- Adds a quest, or one objective of it.
---@param own GFPolestarStep
---@param goal table
local function addQuest(own, goal)
    local only = own.kind == "complete" and tonumber(goal.oi) or nil
    for _, quest in ipairs(own.quests) do
        if quest.id == goal.quest and quest.only == only then
            return
        end
    end
    local count = own.kind == "complete" and math.max(1, #QuestData.Objectives(goal.quest), #Access.Each(goal.objs)) or 0
    own.quests[#own.quests + 1] = {
        id = goal.quest, name = Access.Clean(QuestData.Name(goal.quest) or goal.title or tostring(goal.quest)),
        objectives = count, only = only, isGroup = own.needs.isGroup,
    }
end

--- What the character has to do in one step of Polestar, one entry per place and kind of work.
---@param step table
---@param who table
---@param sure table<number, boolean>
---@param extras table<number, "optional"|"group">|nil  nil: quests the guide only suggests stay out
---@param isSplit boolean|nil
---@return GFPolestarStep[]
local function translate(step, who, sure, extras, isSplit)
    ---@type GFPolestarStep[]
    local list = {}
    local needs = needsOf(step)
    if not needs or step.via or not Access.Ask("Guides", "Matches", step.only, who) then
        return list
    end
    ---@type GFPolestarStep|nil
    local current
    local position = 0
    ---@type table[]  things to use before the next work, not asked for by a quest
    local before = {}

    ---@param kind string
    ---@param goal table
    ---@return GFPolestarStep
    local function open(kind, goal)
        local place, point = placeOf(goal, who)
        ---@type GFPolestarStep
        local own = {
            kind = kind, quests = {}, place = place, at = point, creatures = {}, shown = {}, uses = {},
            person = goal.npc or goal.object or goal.item, needs = needs, goal = position,
        }
        local group = goal.group
        if type(group) == "table" then
            -- Some quests of a step may need others although the step does not.
            own.needs = setmetatable({
                dungeon = needs.dungeon or group.kind == "dungeon" and dungeonTag(group.name) or nil,
                isGroup = needs.isGroup or group.kind ~= "dungeon" or nil,
            }, { __index = needs })
        end
        for _, item in ipairs(before) do
            say(own, "texts", Access.PlainText(item))
            own.uses[#own.uses + 1] = item.item
        end
        before = {}
        list[#list + 1] = own
        return own
    end

    --- Whether a goal belongs to the step begun last.
    ---@param kind string
    ---@param goal table
    ---@return boolean
    local function continues(kind, goal)
        if not current or current.kind ~= kind or #before > 0 or (current.group ~= nil) ~= (goal.group ~= nil) then
            return false
        elseif kind ~= "accept" and current.quests[1].id ~= goal.quest and not (sure[goal.quest] and sure[current.quests[1].id]) then
            return false -- each one that may be missing is passed over on its own
        elseif kind ~= "complete" then
            return current.person == (goal.npc or goal.object or goal.item)
        elseif isSplit and current.quests[1].id ~= goal.quest then
            return false
        end
        local _, point = placeOf(goal, who)
        local yards = point and current.at and ns.Journey.Distance(point, current.at)
        return not point or not current.at or yards ~= nil and yards <= SAME_AREA_YARDS
    end

    ---@type table|nil
    local way
    for index, raw in ipairs(Access.Each(step.goals)) do
        position = index
        if Access.Ask("Guides", "Matches", raw.only, who) then
            local goal = localized(raw)
            local kind = type(goal.quest) == "number" and WORK[goal.t] or nil
            -- Optional quests wait for luck or company, so nothing may depend on them.
            local isExtra = goal.optional and not (kind == "complete" and sure[goal.quest])
                and not (extras and extras[goal.quest] and not sure[goal.quest])
            if kind and not isExtra and hasProfession(goal) then
                if not continues(kind, goal) then
                    current = open(kind, goal)
                    current.group = goal.group
                end
                ---@cast current GFPolestarStep
                addQuest(current, goal)
                if kind == "complete" then
                    say(current, "texts", Access.PlainText(goal))
                    for _, name in ipairs(creaturesOf(goal)) do
                        current.creatures[#current.creatures + 1] = not tContains(current.creatures, name) and name or nil
                    end
                    if goal.t == "use" and goal.item and not tContains(current.uses, goal.item) then
                        current.uses[#current.uses + 1] = goal.item
                    end
                end
                if kind == "accept" and goal.itemName and not (goal.npc or goal.object) then
                    say(current, "texts", ns.L.OWN_USE_ITEM:format(goal.itemName))
                    current.uses[#current.uses + 1] = goal.item
                end
                say(current, "tips", goal.note)
            elseif kind or goal.optional then
                current = nil -- nothing the quests need
            elseif goal.t == "use" and goal.item then
                before[#before + 1] = goal
            elseif goal.t == "collect" or goal.t == "buy" then
                if goal.item then
                    current = open("collect", goal)
                    current.items = { { id = goal.item, count = tonumber(goal.count) or 1 } }
                    current.creatures = creaturesOf(goal)
                    say(current, "texts", Access.PlainText(goal))
                    say(current, "tips", goal.note)
                end
            elseif goal.t == "level" and goal.level then
                current = open("grind", goal)
                current.level = goal.level
                say(current, "tips", goal.note)
            elseif goal.t == "getfp" and not ns.Flights.IsKnown(goal.node) then
                current = open("flight", goal)
                current.place = current.place and { name = Access.Clean(goal.location or ""), map = current.place.map,
                    x = current.place.x, y = current.place.y, isNpc = false }
                say(current, "tips", goal.note)
            elseif goal.t == "sethome" then
                current = open("home", goal)
                current.note = Access.Clean(goal.location or "")
                say(current, "tips", goal.note)
            elseif goal.t == "train" then
                local trainer = not step.when and trainerOf(goal, who)
                if trainer then
                    current = open("trainer", trainer)
                end
            elseif goal.t == "enter" and Access.DUNGEONS[goal.location] then
                current = open("enter", goal)
                current.dungeon = { area = Access.DUNGEONS[goal.location], name = Access.DungeonName(goal.location) }
                current.needs = setmetatable({ dungeon = dungeonTag(goal.location) }, { __index = needs })
            elseif goal.t == "goto" and goal.map then
                way = way or goal
            end
        end
    end
    if #list == 0 and way then
        local own = open("visit", way)
        own.note = Access.Clean(way.text or step.title)
        if not own.place or own.note == "" then
            list[1] = nil
        end
    end
    -- What Polestar says about the whole step belongs to its work.
    ---@type GFPolestarStep|nil
    local main = list[1]
    for _, own in ipairs(list) do
        if own.kind == "complete" then
            main = own
            break
        end
    end
    if main then
        say(main, "tips", step.note)
    end
    return list
end

---@param text any
---@return string|nil
local function labelOf(text)
    return type(text) == "string" and "ps" .. text:gsub("[^%w]", "") or nil
end

---@param ref GFGuideRef
---@param steps table[]
---@param chapter number
---@param firstUid number
---@param isWhole boolean  with everything the guide leaves to the player
---@param isSplit boolean|nil
---@return GFRouteChapter
local function read(ref, steps, chapter, firstUid, isWhole, isSplit)
    local who = Access.Ask("Compat", "GetPlayerInfo") or {}
    ---@type GFPolestarStep[], number[]
    local list, lines = {}, {}
    local sure = sureQuests(steps, who)
    local extras = isWhole and extraQuests(steps, who, sure) or nil
    ---@type string|nil  of a step this character does not have
    local pending
    for index, step in ipairs(steps) do
        pending = labelOf(step.label) or pending
        for _, own in ipairs(translate(step, who, sure, extras, isSplit)) do
            own.label, pending = pending, nil
            own.after = labelOf(step.along)
            own.conditions = own.needs.conditions
            local isSure = own.kind ~= "complete" and own.kind ~= "turnin"
            ---@type number[]
            local quests = {}
            for i, quest in ipairs(own.quests) do
                quests[i], isSure = quest.id, isSure or sure[quest.id] == true
            end
            if not isSure then
                -- Polestar passes over quests the character does not have.
                own.conditions = { { tag = CONDITIONS.onquest, quests = quests }, unpack(own.conditions) }
            end
            list[#list + 1] = own
            lines[#lines + 1] = index * LINES_PER_STEP + math.min(own.goal, LINES_PER_STEP) - 1
        end
    end
    local made = Adapter.MakeSteps(list, firstUid)
    assert(#made == #list, "steps are missing")
    local low, high = Adapter.Levels(ref)
    low = low or UnitLevel("player")
    high = high or low
    for i, step in ipairs(made) do
        local needs = list[i].needs
        step.chapter, step.line, step.level = chapter, lines[i], low + (high - low) * (i - 1) / #made
        step.dungeon, step.dungeonSkip = needs.dungeon, needs.dungeonSkip
        step.isGroup, step.isSolo = needs.isGroup, needs.isSolo
        for _, quest in ipairs(extras and list[i].quests or {}) do
            if extras[quest.id] then
                step.extras = step.extras or {}
                step.extras[quest.id] = extras[quest.id]
            end
        end
    end
    return { name = ref.name, steps = made, tips = 0 }
end

---@type GFStepReader
local Reader = {}
Adapter.readers[Polestar.id] = Reader

function Reader.ReadChapter(ref, chapter, firstUid, isForAll, isSplit)
    local steps, isFresh = Access.Ask("Guides", "Peek", ref.id)
    if type(steps) ~= "table" then
        return nil, ref.name
    end
    local ok, result = pcall(read, ref, steps, chapter, firstUid, not isForAll, isSplit)
    Access.Ask("Guides", "Unpeek", ref.id, isFresh)
    if not ok then
        return nil, tostring(result)
    end
    return result, nil
end

function Reader.CurrentStep(ref, chapter)
    local active = Polestar.GetActive()
    local index = active and active.id == ref.id and Access.Ask("Engine", "GetStepIndex")
    for i, step in ipairs(index and chapter.steps or {}) do
        if step.line >= index * LINES_PER_STEP then
            return i
        end
    end
    return nil
end

function Reader.Identify(ref)
    return table.concat({ PRINT_MARK, ref.id, Polestar.Version(ref.id) }, "\n")
end

-- For the group. Polestar plans a guide anew for each character: it puts steps of earlier guides in
-- and leaves out what cannot be done. Common to everybody are the places in the guide it began with.

---@type table<string, string>
local LETTERS = { accept = "a", complete = "c", turnin = "t" }

---@param guide table
---@param index number
---@return number line  place in the guide as Polestar brings it, or of the last such step before
---@return boolean isOwn  false for a step Polestar has put in
local function lineOf(guide, index)
    if not (guide.base and guide.fromBase) then
        return index, true
    end
    local line, at = 0, 0
    for original, planned in pairs(guide.fromBase) do
        if planned <= index and planned > at then
            line, at = original, planned
        end
    end
    return line, at == index
end

--- Quests a step is about, for this character.
---@param step table
---@param who table
---@param isWhole boolean  with those the guide only suggests
---@return GFSyncTask[]
local function tasksOf(step, who, isWhole)
    ---@type GFSyncTask[], table<string, boolean>
    local tasks, isListed = {}, {}
    if not Access.Ask("Guides", "Matches", step.only, who) then
        return tasks
    end
    for _, goal in ipairs(Access.Each(step.goals)) do
        local letter = type(goal.quest) == "number" and LETTERS[WORK[goal.t]]
        if letter and not isListed[letter .. goal.quest] and (isWhole or not goal.optional)
            and Access.Ask("Guides", "Matches", goal.only, who) then
            isListed[letter .. goal.quest] = true
            tasks[#tasks + 1] = { kind = letter, id = goal.quest }
        end
    end
    return tasks
end

---@return table
local function player()
    return Access.Ask("Compat", "GetPlayerInfo") or {}
end

--- "a12_t13"
---@param step table
---@return string
local function markOf(step)
    ---@type string[]
    local parts = {}
    for i, task in ipairs(tasksOf(step, player(), true)) do
        parts[i] = task.kind .. task.id
    end
    return table.concat(parts, "_")
end

function Reader.Place(print)
    local guide = Access.CurrentGuide()
    if not guide then
        return nil
    end
    local index = Access.Ask("Engine", "GetStepIndex")
    ---@type GFPlaceInGuide
    local place = {
        guide = print, chapter = 1, line = #(guide.base and guide.base.steps or guide.steps) + 1, mark = "",
        step = Access.NumberNow(guide), total = math.max(1, #Access.NumbersOf(guide).list),
    }
    if index then
        local line, isOwn = lineOf(guide, index)
        place.line, place.mark = line, isOwn and "" or markOf(guide.steps[index])
    end
    return place
end

--- Number of a step others are at.
---@param guide table
---@param place GFPlaceInGuide
---@return number
---@return boolean isSame  false: the last step before it
local function numberAt(guide, place)
    local known = Access.NumbersOf(guide)
    if place.mark ~= "" then
        ---@type table<string, boolean>
        local wanted = {}
        for part in place.mark:gmatch("[^_]+") do
            wanted[part] = true
        end
        local who = player()
        for number, index in ipairs(known.indices) do
            for _, task in ipairs(tasksOf(guide.steps[index], who, true)) do
                if wanted[task.kind .. task.id] then
                    return number, true
                end
            end
        end
    end
    local base = guide.base or guide
    if place.line > #base.steps then
        return math.max(1, #known.list), true -- done with the guide
    end
    local line = place.line
    while line > 0 and guide.fromBase and not guide.fromBase[line] do
        line = line - 1
    end
    if line < 1 then
        return 1, false
    end
    local index = guide.fromBase and guide.fromBase[line] or line
    local number = Access.Ask("Engine", "StepNumberOf", guide, index) or 1
    if known.indices[number] == index then
        return number, line == place.line and place.mark == ""
    end
    return math.max(1, number - 1), false
end

function Reader.FindPlace(place)
    local guide = Access.CurrentGuide()
    if not guide then
        return nil
    end
    local number, isSame = numberAt(guide, place)
    ---@type string|nil
    local text
    if isSame then
        -- How far the player is with it says nothing about the others.
        text = Polestar.GetStepLines(number)[1].text:gsub("\n.*", ""):gsub("%s+%d+/%d+$", "")
    end
    return { ahead = number - Access.NumberNow(guide), isSame = isSame, text = text }
end

function Reader.GoTo(number)
    Polestar.SetStep(number)
    return select(2, Polestar.GetActive()) == number
end

function Reader.CurrentTasks()
    local guide, index = Access.CurrentGuide(), Access.Ask("Engine", "GetStepIndex")
    local step = guide and index and guide.steps[index]
    return step and tasksOf(step, player(), false) or {}
end

function Reader.Content()
    local guide = Access.CurrentGuide()
    if not guide then
        return nil, 0, function() end
    end
    local known = Access.NumbersOf(guide)
    return known, #known.list, function(add)
        local who = player()
        for index, step in ipairs(guide.steps) do
            local number = Access.Ask("Engine", "StepNumberOf", guide, index)
            if step.along or known.indices[number] == index then
                for _, task in ipairs(tasksOf(step, who, true)) do
                    add(task.id)
                end
            end
        end
    end
end
