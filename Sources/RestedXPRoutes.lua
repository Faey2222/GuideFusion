local _, ns = ...

local Access, Graph, QuestData = ns.RestedXP, ns.Graph, ns.QuestData

-- Second half of the RestedXP adapter: takes the steps of loaded guides over into own
-- routes and hands finished routes back to RestedXP as ordinary guides.
---@class GFRouteAdapter
local Adapter = {}
ns.RouteAdapter = Adapter

-- How to take steps over from the guides of other addons.
---@class GFStepReader
---@field ReadChapter fun(ref: GFGuideRef, chapter: number, firstUid: number, isForAll: boolean|nil, isSplit: boolean|nil): GFRouteChapter|nil, string|nil
---@field CurrentStep fun(ref: GFGuideRef, chapter: GFRouteChapter): number|nil
---@field Identify fun(ref: GFGuideRef): string  the same for everyone with the same guide
---@field Place fun(print: string): GFPlaceInGuide|nil  where the player is in the running guide
---@field FindPlace fun(place: GFPlaceInGuide): GFFoundPlace|nil  the place of someone else in the same guide
---@field GoTo fun(number: number): boolean
---@field CurrentTasks fun(): GFSyncTask[]
---@field Content fun(): table|nil, number, fun(add: fun(id: any))  another table if it changed, number of steps, all quests
---@type table<string, GFStepReader>  by source
Adapter.readers = {}

local GROUP_PREFIX = "GuideFusion: "
local ARRIVE_YARDS = 20

-- State of a running guide. It must not end up in a stored route.
---@type table<string, boolean>
local RUNTIME_KEYS = {
    frame = true, container = true, guide = true, active = true, completed = true, skip = true,
    activeItems = true, activeSpells = true, activeMacros = true, lastStep = true, include = true,
    tipWindow = true, tooltip = true,
}
---@type table<string, "accepts"|"completes"|"turnins">
local QUEST_TAGS = {
    accept = "accepts", daily = "accepts", acceptmultiple = "accepts", complete = "completes",
    collect = "completes", turnin = "turnins", turninmultiple = "turnins", dailyturnin = "turnins",
}
---@type table<string, boolean>  tag -> needs the quest turned in
local CONDITION_TAGS = { isOnQuest = false, isQuestComplete = false, isQuestTurnedIn = true }
---@type table<string, boolean>
local TRAVEL_TAGS = { fly = true, hs = true, deathskip = true }
---@type table<string, boolean>
local DUTY_TAGS = {
    train = true, trainer = true, fp = true, home = true, skill = true, xp = true, equip = true,
    collect = true, bankdeposit = true, bankwithdraw = true, engrave = true,
}

---@class GFRouteChapter
---@field name string
---@field steps GFStep[]
---@field tips number        steps before the first real one
---@field kept number|nil    see Lore.Keep

---@class GFOwnStep
---@field kind "accept"|"complete"|"turnin"|"enter"|"grind"|"collect"|"visit"|"flight"|"home"|"trainer"
---@field level number|nil         to reach by fighting
---@field quests { id: number, name: string, objectives: number, isGroup: boolean|nil, only: number|nil }[]  only: a single objective
---@field place GFPlace|nil
---@field more GFPlace[]|nil        further places, shown on the map
---@field creatures string[]|nil
---@field dungeon { area: number|nil, name: string }|nil  without an area it is entered at the door
---@field items { id: number, count: number }[]|nil  to collect
---@field note string|nil           a line of its own
---@field texts string[]|nil        what to do, instead of what the game says
---@field tips string[]|nil         advice, below everything else
---@field uses number[]|nil         items that get a button
---@field conditions { tag: string, quests: number[] }[]|nil
---@field label string|nil
---@field after string|nil          runs alongside until the step with this label

--- RestedXP keeps some of its own functions inside steps. They are stored by name.
---@return GFGraphOptions
function Adapter.StoreOptions()
    local rxp = Access.GetRXP()
    local functions = rxp and rxp.functions or {}
    ---@type table<function, string>
    local names = {}
    for name, value in pairs(functions) do
        if type(name) == "string" and type(value) == "function" then
            names[value] = name
        end
    end
    return {
        skip = RUNTIME_KEYS,
        nameOf = function(value) return names[value] end,
        byName = function(name)
            return rawget(functions, name) or rxp and rxp.isOwn and rxp.Placeholder(name) or nil
        end,
    }
end

---@param raw table
---@param chapter number
---@param uid number
---@param level number
---@return GFStep
local function describe(raw, chapter, uid, level)
    ---@type GFStep
    local step = {
        uid = uid, chapter = chapter, level = level, raw = raw,
        accepts = {}, completes = {}, turnins = {}, conditions = {},
        hasDuty = false, isTravel = false,
        label = raw.label, after = raw.completewith, needsLabel = raw.requires,
        dungeon = raw.dungeon, dungeonSkip = raw.dungeonskip,
        isGroup = raw.group == true or nil, isSolo = raw.solo == true or nil,
    }
    local hasOtherDuty = false
    for _, element in ipairs(raw.elements or {}) do
        local tag = element.tag
        -- What is collected has the ids of items there.
        local ids = element.questIds or tag ~= "collect" and type(element.ids) == "table" and element.ids
            or element.questId and { element.questId } or nil
        local list = QUEST_TAGS[tag]
        if list and ids then
            for _, id in pairs(ids) do
                step[list][#step[list] + 1] = id
            end
        elseif CONDITION_TAGS[tag] ~= nil and ids then
            local quests = {}
            for _, id in pairs(ids) do
                quests[#quests + 1] = tonumber(id)
            end
            step.conditions[#step.conditions + 1] = { isDone = CONDITION_TAGS[tag], quests = quests }
        elseif tag == "xp" and element.level then
            -- Without a text it only checks the level.
            if not element.textOnly and not element.reverseLogic then
                step.grindTo, step.hasDuty = element.level, true
            end
        elseif TRAVEL_TAGS[tag] then
            step.isTravel = true
        elseif DUTY_TAGS[tag] then
            step.hasDuty, hasOtherDuty = true, true
        end
        if Access.IsRoutePoint(element) and element.wx then
            step.map, step.wx, step.wy, step.instance = element.zone, element.wx, element.wy, element.instance
        end
    end
    if hasOtherDuty then
        step.grindTo = nil
    end
    return step
end

--- First line of a step, without colours and pictures.
---@param step GFStep
---@return string|nil
---@return string|nil brief  only the names, if the line is nothing but an order to kill and loot
function Adapter.StepText(step)
    local rxp = Access.GetRXP()
    for line in (rxp and Access.StepText(step.raw, rxp) or ""):gmatch("[^\n]+") do
        local foes, loot = Access.ReadOrder(line, rxp)
        line = strtrim((line:gsub("|T.-|t", ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")))
        if line ~= "" then
            return line, foes and loot and table.concat(#loot > 0 and loot or foes, ", ") or nil
        end
    end
    return nil, nil
end

---@param guide table
---@return number|nil low
---@return number|nil high
local function levelsOf(guide)
    local low, high = tostring(guide.name):match("(%d+)%s*%-%s*(%d+)")
    return tonumber(low), tonumber(high)
end

--- Levels a guide is made for, from its name or else from its quests.
---@param ref GFGuideRef
---@return number|nil low
---@return number|nil high
---@return boolean isMeasured  from its quests
function Adapter.Levels(ref)
    local low, high = levelsOf(ref.handle)
    if low then
        return low, high, false
    end
    local info = ns.DungeonIndex.Get(ref)
    return info and info.low, info and info.high, true
end

--- Whether a dynamic guide can take steps over from a guide.
---@param ref GFGuideRef
---@return boolean
function Adapter.CanRead(ref)
    return ns.Sources.CanAdapt(ref) or Adapter.readers[ref.sourceId] ~= nil and not ref.isSide
end

--- Whether all steps of a guide that belong to a dungeon say so.
---@param ref GFGuideRef
---@return boolean
function Adapter.MarksDungeons(ref)
    return Adapter.readers[ref.sourceId] ~= nil
end

--- Reads a chapter with all its dungeon variants.
---@param ref GFGuideRef
---@param chapter number
---@param firstUid number
---@param isForAll boolean|nil  steps for groups and for lone players, else as set in RestedXP
---@param isSplit boolean|nil   every quest gets steps of its own, where the source can do that
---@return GFRouteChapter|nil
---@return string|nil err
function Adapter.ReadChapter(ref, chapter, firstUid, isForAll, isSplit)
    local reader = Adapter.readers[ref.sourceId]
    if reader then
        return reader.ReadChapter(ref, chapter, firstUid, isForAll, isSplit)
    end
    local rxp = Access.GetRXP()
    if not rxp then
        return nil, ref.name
    end
    local logic = rxp.stepLogic
    local dungeonCheck = logic and logic.DungeonCheck
    if dungeonCheck then
        logic.DungeonCheck = function(step) return not step.disabled end
    end
    local groupCheck = isForAll and logic and logic.GroupCheck
    if groupCheck then
        logic.GroupCheck = function() return true end
    end
    local ok, result = Access.WithoutSideEffects(rxp, function()
        local guide = rxp:FetchGuide(Access.LiveGuide(rxp, ref))
        if not guide or not guide.steps then
            return nil
        end
        local processed = rxp.ProcessGuideTable(guide)
        local all = {}
        for _, list in ipairs({ processed.tips or {}, processed.steps }) do
            for _, step in ipairs(list) do
                all[#all + 1] = step
            end
        end
        local raws = Graph.Copy(all, { skip = RUNTIME_KEYS })
        local low, high = levelsOf(guide)
        low = low or UnitLevel("player")
        high = high or low
        ---@type GFStep[]
        local steps = {}
        for i, raw in ipairs(raws) do
            -- RestedXP derives these while a guide runs.
            if raw.sticky == true then
                raw.sticky = nil
            end
            steps[i] = describe(raw, chapter, firstUid + i - 1, low + (high - low) * (i - 1) / #raws)
            -- RestedXP counts lines of the guide, so the number is the same for every class.
            steps[i].line = (tonumber(raw.stepId) or 0) - (tonumber(guide.guideId) or 0)
        end
        return { name = ref.name, steps = steps, tips = #(processed.tips or {}) }
    end)
    if dungeonCheck then
        logic.DungeonCheck = dungeonCheck
    end
    if groupCheck then
        logic.GroupCheck = groupCheck
    end
    if not ok or not result then
        return nil, ok and ref.name or tostring(result)
    end
    return result, nil
end

---@param text string
---@return string
local function clean(text)
    return (text:gsub("%-%-+", "-"):gsub("[<>\r\n|]", " "))
end

---@param own GFOwnStep
---@param lines string[]
local function writeStep(own, lines)
    local L = ns.L
    local function add(text, ...)
        lines[#lines + 1] = select("#", ...) > 0 and text:format(...) or text
    end
    ---@param list string[]|nil
    local function addAll(list)
        for _, text in ipairs(list or {}) do
            add("%s", ">>" .. clean(text))
        end
    end
    add("step")
    if own.label then
        add("#label %s", own.label)
    end
    if own.after then
        add("#completewith %s", own.after)
    end
    for _, condition in ipairs(own.conditions or {}) do
        add(".%s %s", condition.tag, table.concat(condition.quests, ","))
    end
    if own.kind == "grind" then
        if own.place and own.place.map then
            add(".goto %d,%.2f,%.2f", own.place.map, own.place.x, own.place.y)
        end
        add(".xp %d >>%s", own.level, L.OWN_LEVEL:format(own.level))
        addAll(own.tips)
        return
    end
    if own.kind == "enter" then
        add("#gfdungeon %s", clean(own.dungeon.name))
    end
    local place = own.place
    local note = own.note and clean(own.note)
    if place and place.map and (own.kind == "visit" or own.kind == "enter" and not own.dungeon.area) then
        if own.kind == "enter" and note then
            add(">>" .. note)
        end
        add(".goto %d,%.2f,%.2f,%d >>%s", place.map, place.x, place.y, ARRIVE_YARDS,
            own.kind == "enter" and L.OWN_ENTER:format(clean(own.dungeon.name)) or note or clean(place.name))
        addAll(own.tips)
        return
    end
    if place and place.map then
        for _, other in ipairs(own.more or {}) do
            if other.map then
                add(".goto %d,%.2f,%.2f,0,0", other.map, other.x, other.y)
            end
        end
        add(".goto %d,%.2f,%.2f", place.map, place.x, place.y)
    end
    if note then
        add(">>" .. note)
    end
    if own.kind == "enter" then
        add(".subzone %d >>%s", own.dungeon.area, L.OWN_ENTER:format(clean(own.dungeon.name)))
        addAll(own.tips)
        return
    end
    if own.kind == "home" or own.kind == "trainer" then
        add(".%s >>%s", own.kind, own.kind == "home" and L.OWN_HOME:format(clean(own.note or "")) or L.OWN_TRAINER)
        if place and place.isNpc then
            add(".target %s", clean(place.name))
        end
        addAll(own.tips)
        return
    end
    if own.kind == "flight" then
        add(".fp %s >>%s", clean(place and place.name or ""), L.OWN_FLIGHT:format(clean(place and place.name or "")))
        addAll(own.tips)
        return
    end
    addAll(own.texts)
    for _, item in ipairs(own.uses or {}) do
        add(".use %d", item)
    end
    if place and place.name ~= "" and own.kind ~= "complete" and own.kind ~= "collect" then
        add(">>" .. (place.isNpc and L.OWN_TALK or L.OWN_USE):format(clean(place.name)))
    end
    for _, item in ipairs(own.items or {}) do
        add(".collect %d,%d", item.id, item.count)
    end
    for _, quest in ipairs(own.quests) do
        if own.kind == "accept" then
            add(".accept %d >>%s", quest.id, L.OWN_ACCEPT:format(clean(quest.name)) .. (quest.isGroup and " (" .. L.GROUP_QUEST .. ")" or ""))
        elseif own.kind == "turnin" then
            add(".turnin %d >>%s", quest.id, L.OWN_TURNIN:format(clean(quest.name)))
        else
            for objective = quest.only or 1, quest.only or quest.objectives do
                add(".complete %d,%d", quest.id, objective)
            end
        end
    end
    if place and place.isNpc and place.name ~= "" and own.kind ~= "complete" and own.kind ~= "collect" then
        add(".target %s", clean(place.name))
    end
    for _, name in ipairs(own.creatures or {}) do
        add(".mob %s", clean(name))
    end
    addAll(own.tips)
end

---@param rxp table
---@param text string
---@return boolean ok
---@return table|nil guide
local function parse(rxp, text)
    return Access.WithoutSideEffects(rxp, function()
        return (rxp.ParseGuide("#forever\n#classic\n#group GuideFusion\n#name Own steps\n" .. text .. "\n"))
    end)
end

--- Turns own steps into RestedXP steps, through RestedXP's documented guide language.
---@param own GFOwnStep[]
---@param firstUid number
---@return GFStep[]
function Adapter.MakeSteps(own, firstUid)
    ---@type string[]
    local lines = {}
    for _, step in ipairs(own) do
        writeStep(step, lines)
    end
    local ok, guide = parse(Access.GetRXP(), table.concat(lines, "\n"))
    ---@type GFStep[]
    local steps = {}
    for i, raw in ipairs(ok and guide and guide.steps or {}) do
        steps[i] = describe(Graph.Copy(raw, { skip = RUNTIME_KEYS }), 1, firstUid + i - 1, 1)
    end
    return steps
end

--- Puts the order before the bare objectives. RestedXP takes their text from the game, which
--- answers late or not at all. Done here so that routes stored earlier say it as well.
---@param raw table
local function addOrder(raw)
    ---@type number|nil, string[], table<number, boolean>
    local first, orders, seen = nil, {}, {}
    for i, element in ipairs(raw.elements or {}) do
        if element.tag == "complete" and not element.rawtext then
            first = first or i
            if not seen[element.questId] then
                seen[element.questId] = true
                orders[#orders + 1] = QuestData.Task(element.questId)
            end
        elseif element.rawtext or type(element.text) == "string" and strtrim(element.text) ~= "" then
            return
        end
    end
    if first and #orders > 0 then
        table.insert(raw.elements, first, { text = clean(table.concat(orders, ". ")), textOnly = true, isOrder = true, step = raw })
    end
end

--- A step as RestedXP needs it, without what the plan leaves out.
---@param entry GFPlanEntry
---@param labels table<string, boolean>  labels that exist in the chapter
---@return table
local function finish(entry, labels)
    ---@type table
    local raw = Graph.Copy(entry.step.raw)
    local rxp = Access.GetRXP()
    if raw.gfsource and rxp and not rxp.isOwn then
        -- Made while RestedXP was not there: it has to read the step itself.
        local ok, guide = parse(rxp, raw.gfsource)
        raw = ok and guide and guide.steps and guide.steps[1] and Graph.Copy(guide.steps[1], { skip = RUNTIME_KEYS }) or raw
    end
    raw.stepId = entry.step.uid
    raw.label = entry.label
    raw.completewith = entry.after
    if raw.completewith and raw.completewith ~= "next" and not labels[raw.completewith] then
        raw.completewith = nil
    end
    if raw.requires and not labels[raw.requires] then
        raw.requires = nil
    end
    -- The route has chosen its dungeons, RestedXP's own selection must not filter again.
    raw.dungeon, raw.dungeonskip = nil, nil
    raw.group, raw.solo = nil, nil -- the same goes for groups
    if entry.without then
        ---@type table<table, boolean>
        local removed = {}
        for _, element in ipairs(raw.elements) do
            if QUEST_TAGS[element.tag] and element.questId and entry.without[element.questId] then
                removed[element] = true
            end
        end
        local elements = {}
        for _, element in ipairs(raw.elements) do
            if not removed[element] and not removed[element.parent] then
                elements[#elements + 1] = element
            end
        end
        raw.elements = elements
    end
    addOrder(raw)
    return raw
end

---@param entries GFPlanEntry[]
---@return table<number, table[]>  chapter -> RestedXP steps
local function finishAll(entries)
    ---@type table<number, table<string, boolean>>
    local labels = {}
    for _, entry in ipairs(entries) do
        local chapter = entry.step.chapter
        labels[chapter] = labels[chapter] or {}
        if entry.label then
            labels[chapter][entry.label] = true
        end
    end
    ---@type table<number, table[]>
    local chapters = {}
    for _, entry in ipairs(entries) do
        local chapter = entry.step.chapter
        chapters[chapter] = chapters[chapter] or {}
        table.insert(chapters[chapter], finish(entry, labels[chapter]))
    end
    return chapters
end

--- The route as chapters for map and tree, without telling RestedXP about it.
---@param route GFRoute
---@return GFChapter[]
function Adapter.Preview(route)
    local rxp = Access.GetRXP()
    local finished = finishAll(route.entries)
    ---@type GFChapter[]
    local chapters = {}
    for i, name in ipairs(route.chapterNames) do
        if finished[i] then
            local nodes, dungeons = Access.ReadNodes(finished[i], rxp)
            local questIds, goals = Access.QuestsOf(finished[i])
            chapters[#chapters + 1] = {
                ref = Adapter.RefOf(route, i), name = name, nodes = nodes,
                dungeons = dungeons, skippedDungeons = {},
                steps = #finished[i], quests = #questIds, questIds = questIds, goals = goals,
            }
        end
    end
    return chapters
end

---@param route GFRoute
---@param chapter number
---@return string
local function guideName(route, chapter)
    return ("Part %02d %s"):format(chapter, clean(route.chapterNames[chapter]):gsub("[;\\]", " "))
end

---@param route GFRoute
---@return string
local function groupName(route)
    return GROUP_PREFIX .. route.name
end

---@param route GFRoute
---@param chapter number
---@return GFGuideRef
function Adapter.RefOf(route, chapter)
    local group, name = groupName(route), guideName(route, chapter)
    return {
        id = ("%s||%s"):format(group, name), sourceId = Access.source.id,
        name = route.chapterNames[chapter], group = group, revision = tostring(route.version),
        handle = { group = group, name = name },
    }
end

--- Takes a route out of RestedXP's guide list.
---@param route GFRoute
function Adapter.Unregister(route)
    local rxp = Access.GetRXP()
    if not rxp then
        return
    end
    local group = groupName(route)
    for index, guide in pairs(rxp.guides) do
        if type(index) == "string" and guide.group == group then
            rxp.guides[index] = nil
        end
    end
    rxp.guideList[group] = nil
end

--- Adds a route to RestedXP's guide list, replacing its older version.
---@param route GFRoute
---@return boolean
function Adapter.Register(route)
    local rxp = Access.GetRXP()
    if not rxp or type(rxp.AddGuide) ~= "function" then
        return false
    end
    Adapter.Unregister(route)
    local finished = finishAll(route.entries)
    ---@type string|nil
    local following
    for chapter = #route.chapterNames, 1, -1 do
        if finished[chapter] then
            local name = guideName(route, chapter)
            local guide = {
                group = groupName(route), name = name, displayname = route.chapterNames[chapter],
                version = route.version, forever = "", next = following, steps = finished[chapter],
                gfroute = route.id, gfchapter = chapter,
            }
            guide.key = rxp.BuildGuideKey(guide)
            rxp.AddGuide(guide)
            following = name
        end
    end
    -- AddGuide appends in the order of the calls, the menu lists them in this order.
    local names = rxp.guideList[groupName(route)] and rxp.guideList[groupName(route)].names_
    if names then
        table.sort(names, function(a, b) return a.name < b.name end)
    end
    if rxp.RXPFrame and type(rxp.RXPFrame.GenerateMenuTable) == "function" then
        pcall(rxp.RXPFrame.GenerateMenuTable)
    end
    return true
end

--- Which step of which route RestedXP currently shows.
---@return string|nil routeId
---@return number|nil uid
---@return number|nil chapter
function Adapter.Progress()
    local rxp = Access.GetRXP()
    local guide = rxp and rxp.currentGuide
    if not guide or not guide.gfroute then
        return nil, nil, nil
    end
    local ok, index = pcall(rxp.GetGuideProgress)
    local step = ok and guide.steps and guide.steps[index]
    return guide.gfroute, step and step.stepId, guide.gfchapter
end

--- Index of the step RestedXP shows, if the chapter is its running guide.
---@param ref GFGuideRef
---@param chapter GFRouteChapter
---@return number|nil
function Adapter.CurrentStep(ref, chapter)
    local reader = Adapter.readers[ref.sourceId]
    if reader then
        return reader.CurrentStep(ref, chapter)
    end
    local active, index = Access.source.GetActive()
    local guide = Access.GetRXP().currentGuide
    local current = active and active.id == ref.id and guide and guide.steps and guide.steps[index]
    for i, step in ipairs(chapter.steps) do
        if current and step.raw.stepId == current.stepId then
            return i
        end
    end
    return nil
end

--- Whether everything of the running guide is done and none comes after it. The guide addon then stays at the last step.
---@return boolean
function Adapter.HasEnded()
    local rxp = Access.GetRXP()
    local guide = rxp and rxp.currentGuide
    local steps = guide and not guide.empty and not guide.next and guide.steps
    local ok, index = pcall(rxp and rxp.GetGuideProgress or error)
    if not (steps and ok and #steps > 0 and index == #steps and steps[index].completed) then
        return false
    end
    -- What runs alongside may still be open.
    for _, step in ipairs(rxp.RXPFrame and rxp.RXPFrame.activeSteps or {}) do
        if step.active and not step.completed and not step.tip then
            return false
        end
    end
    return true
end

--- Leaves the running guide, as RestedXP's own menu does.
function Adapter.Stop()
    local rxp = Access.GetRXP()
    if rxp and rxp.emptyGuide and not InCombatLockdown() then
        rxp:LoadGuide(rxp.emptyGuide)
    end
end

--- Lets a new route begin at its first step, even if one of the same name was there before.
---@param route GFRoute
function Adapter.Rewind(route)
    local rxp = Access.GetRXP()
    local guide = rxp and Access.LiveGuide(rxp, Adapter.RefOf(route, 1))
    if guide and type(rxp.SaveGuideProgress) == "function" then
        rxp.SaveGuideProgress(guide, 1)
    end
end

--- Starts the chapter of a route that holds a step.
---@param route GFRoute
---@param uid number|nil  first step without
---@return boolean
---@return string|nil err
function Adapter.Activate(route, uid)
    local target = route.entries[1]
    for _, entry in ipairs(route.entries) do
        if uid and entry.step.uid == uid then
            target = entry
            break
        end
    end
    if not target then
        return false, ns.L.ROUTE_EMPTY
    end
    local chapter, step = target.step.chapter, 0
    for _, entry in ipairs(route.entries) do
        if entry.step.chapter == chapter then
            step = step + 1
        end
        if entry == target then
            break
        end
    end
    local rxp = Access.GetRXP()
    local ref = Adapter.RefOf(route, chapter)
    local guide = rxp and Access.LiveGuide(rxp, ref)
    if not guide then
        return false, ns.L.GUIDE_GONE
    end
    if InCombatLockdown() then
        return false, ns.L.IN_COMBAT
    end
    if type(rxp.SaveGuideProgress) == "function" then
        rxp.SaveGuideProgress(guide, step)
    end
    rxp:LoadGuide(guide)
    return true, nil
end

--- What the character has done and can do.
---@return GFFacts
function Adapter.Facts()
    local rxp = Access.GetRXP()
    local level = UnitLevel("player")
    local range = GetQuestGreenRange and tonumber((GetQuestGreenRange("player")))
    ---@param name string
    ---@param id number
    ---@return boolean
    local function ask(name, id)
        local ok, result = pcall(rxp[name], id)
        return ok and result and true or false
    end
    return {
        level = level,
        greenRange = range or 5 + math.floor(level / 10),
        IsDone = function(id) return ask("IsQuestTurnedIn", id) end,
        IsOnQuest = function(id) return ask("IsOnQuest", id) end,
        IsReady = function(id) return ask("IsQuestComplete", id) end,
        IsPlanned = function() return false end,
        QuestLevel = ns.QuestData.Level,
        Prerequisites = ns.QuestData.Prerequisites,
    }
end

--- Dungeons RestedXP has switched on.
---@return table<string, boolean>
function Adapter.ChosenDungeons()
    local rxp = Access.GetRXP()
    local profile = rxp and rxp.settings and rxp.settings.profile
    local chosen = {}
    for tag, isEnabled in pairs(profile and profile.dungeons or {}) do
        chosen[tag] = isEnabled and true or nil
    end
    return chosen
end

---@param tag string
---@return string
function Adapter.DungeonName(tag)
    return Access.DungeonNames(Access.GetRXP())[tag] or ns.QuestData.DungeonName(tag) or tag
end
