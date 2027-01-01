local _, ns = ...

-- The only file that knows Polestar. It reads the guides Polestar has loaded and calls the
-- same functions as Polestar's own window. Neither code nor pictures of it are copied, and its
-- guides are only read: a dynamic guide takes the steps it needs, see PolestarRoutes.lua. Its functions may change with every version, so each call
-- is guarded and a version that lacks one of them counts as not installed.
---@class GFPolestarSource: GFSource
local Polestar = { id = "polestar", title = "Polestar" }

local REQUIRED = {
    [""] = { "On" },
    Guides = { "List", "Get", "Peek", "Unpeek", "Matches", "GuideMatches", "Levels" },
    Engine = {
        "GetGuide", "GetStepIndex", "GetStepView", "StepNumberOf", "StepTotalOf", "SetGuide", "Next", "Prev", "Goto",
        "ToggleGoal", "StepPasses",
    },
    Compat = { "GetPlayerInfo", "MapToWorld" },
}

---@type table<string, GFNodeKind>
local KINDS = {
    accept = "accept", turnin = "turnin", complete = "complete", kill = "complete", collect = "complete",
    use = "complete", interact = "complete", explore = "complete", fly = "travel", hearth = "travel",
}
---@type table<string, GFTravelMode>
local MODES = { fly = "fly", hearth = "hearth" }
local HEARTHSTONE = 6948
---@type table<string, string>  Media names for lines that are no quest work
local ICONS = { talk = "talk", ["goto"] = "waypoint", enter = "waypoint", getfp = "flight", buy = "bag", vendor = "bag" }
---@type table<GFNodeKind, number>
local PRIORITY = { path = 0, travel = 1, complete = 2, accept = 3, turnin = 4, dungeon = 5 }

-- Dungeons by the area whose name the game knows in every language.
---@type table<string, number>
local DUNGEONS = {
    ["Ragefire Chasm"] = 2437, ["The Deadmines"] = 1581, ["Wailing Caverns"] = 718, ["Shadowfang Keep"] = 209,
    ["Blackfathom Deeps"] = 719, ["The Stockade"] = 717, ["Gnomeregan"] = 721, ["Razorfen Kraul"] = 491,
    ["Razorfen Downs"] = 722, ["Uldaman"] = 1337, ["Zul'Farrak"] = 1176, ["Maraudon"] = 2100,
    ["Blackrock Depths"] = 1584, ["Scholomance"] = 2057, ["Stratholme"] = 2017, ["Dire Maul"] = 2557,
    ["Ruins of Lordaeron"] = 153, ["City of Dalaran"] = 16544, ["The Hall of Thanes"] = 16919,
}

-- Ways that depend on where the character is or on what the player picked. A plan made
-- beforehand leaves them out, only the running step can tell.
---@type table<string, boolean>
local ALTERNATIVES = { zone = true, subzone = true, group = true, way = true }

local MAX_ALONGSIDE = 3
local MAX_TARGETS = 12
local VIEW_SECONDS = 3
local SAME_SPOT_YARDS = 15

---@type table|nil  Polestar the last time all functions were there
local checked

---@return table|nil
local function getAddon()
    local addon = rawget(_G, "Polestar")
    if type(addon) ~= "table" then
        return nil
    end
    if checked ~= addon then
        for part, names in pairs(REQUIRED) do
            local owner = part == "" and addon or addon[part]
            for _, name in ipairs(names) do
                if type(owner) ~= "table" or type(owner[name]) ~= "function" then
                    return nil
                end
            end
        end
        checked = addon
    end
    return addon
end

--- Calls a function of Polestar that may be missing or fail.
---@param part string
---@param name string
---@return any
---@return any
---@return any
local function ask(part, name, ...)
    local addon = getAddon()
    local owner = addon and (part == "" and addon or addon[part])
    local call = type(owner) == "table" and owner[name]
    if type(call) ~= "function" then
        return nil
    end
    local ok, first, second, third = pcall(call, ...)
    if not ok then
        return nil
    end
    return first, second, third
end

function Polestar.IsAvailable()
    return getAddon() ~= nil
end

--- Whether Polestar is there but does not fit to this version of GuideFusion.
---@return boolean
function Polestar.IsMismatched()
    return type(rawget(_G, "Polestar")) == "table" and getAddon() == nil
end

-- Guides -------------------------------------------------------------------------------------

---@param text any
---@return string
local function clean(text)
    return type(text) == "string" and strtrim((text:gsub("|T.-|t", ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))) or ""
end

--- What decides about the steps of every guide: character, version, chosen dungeons.
---@return string
local function readChoices()
    local who = ask("Compat", "GetPlayerInfo") or {}
    local addon = getAddon()
    ---@type string[]
    local answers = {}
    local state = ask("", "CharState")
    for map, answer in pairs(type(state) == "table" and type(state.dungeons) == "table" and state.dungeons or {}) do
        answers[#answers + 1] = tostring(map) .. "=" .. tostring(answer)
    end
    table.sort(answers)
    return table.concat({
        tostring(addon and addon.version), tostring(who.class), tostring(who.race), tostring(who.faction),
        tostring(ask("", "Get", "behavior.dungeons")), table.concat(answers, ","),
    }, ":")
end

-- Asked for many times in a row, but it changes at most when the player decides something.
---@type string|nil, number
local knownChoices, choicesTill = nil, 0

---@return string
local function choices()
    if not knownChoices or GetTime() >= choicesTill then
        knownChoices, choicesTill = readChoices(), GetTime() + VIEW_SECONDS
    end
    return knownChoices
end

---@param category any
---@return string
local function groupOf(category)
    local key = type(category) == "string" and "POLESTAR_" .. category or "POLESTAR_Leveling"
    return "Polestar: " .. (ns.L[key] or category)
end

---@param guide table  a guide or its header
---@param revision string
---@return GFGuideRef
local function makeRef(guide, revision)
    local low, high = ask("Guides", "Levels", guide)
    local name = clean(guide.title)
    if type(low) == "number" and type(high) == "number" and not name:find("^%d+%s*%-%s*%d+%s") then
        name = ("%d-%d %s"):format(low, high, name)
    end
    return {
        id = guide.id, sourceId = Polestar.id, name = name, group = groupOf(guide.category),
        revision = revision .. ":" .. tostring(guide.version),
        isSide = guide.category ~= nil and guide.category ~= "Leveling" or nil,
        handle = { id = guide.id, name = name, low = low or math.huge },
    }
end

---@type GFGuideRef[]|nil, string|nil
local listed, listedFor = nil, nil

function Polestar.GetGuides()
    local list = ask("Guides", "List")
    if type(list) ~= "table" then
        return {}
    end
    local revision = choices()
    if listed and listedFor == revision .. #list then
        return listed
    end
    local who = ask("Compat", "GetPlayerInfo")
    ---@type GFGuideRef[]
    local refs = {}
    for _, header in ipairs(list) do
        if type(header.id) == "string" and ask("Guides", "GuideMatches", header, who) then
            refs[#refs + 1] = makeRef(header, revision)
        end
    end
    table.sort(refs, function(a, b)
        if a.isSide ~= b.isSide then
            return not a.isSide
        elseif a.group ~= b.group then
            return a.group < b.group
        elseif a.handle.low ~= b.handle.low then
            return a.handle.low < b.handle.low
        elseif a.name ~= b.name then
            return a.name < b.name
        end
        return a.id < b.id
    end)
    listed, listedFor = refs, revision .. #list
    return refs
end

---@return table|nil
local function currentGuide()
    local guide = ask("Engine", "GetGuide")
    return type(guide) == "table" and type(guide.steps) == "table" and guide or nil
end

-- Steps have the numbers Polestar shows. Those it hides share the number of the next one.
---@class GFPolestarNumbers
---@field guide table
---@field revision string
---@field count number
---@field indices number[]  number -> place in the guide
---@field list number[]     all numbers
---@type GFPolestarNumbers|nil
local numbers

---@param guide table
---@return GFPolestarNumbers
local function numbersOf(guide)
    local revision = choices()
    if not numbers or numbers.guide ~= guide or numbers.revision ~= revision or numbers.count ~= #guide.steps then
        numbers = { guide = guide, revision = revision, count = #guide.steps, indices = {}, list = {} }
        for index = 1, #guide.steps do
            local number, isHidden = ask("Engine", "StepNumberOf", guide, index)
            if number and not isHidden and not numbers.indices[number] then
                numbers.indices[number] = index
                numbers.list[#numbers.list + 1] = number
            end
        end
    end
    return numbers
end

---@param guide table
---@return number  the last one when the guide is finished
local function currentNumber(guide)
    local index = ask("Engine", "GetStepIndex")
    local total = math.max(1, #numbersOf(guide).list)
    return index and math.min(total, (ask("Engine", "StepNumberOf", guide, index))) or total
end

function Polestar.GetActive()
    local guide = currentGuide()
    if not guide then
        return nil, nil
    end
    return makeRef(guide, choices()), currentNumber(guide)
end

-- Resting ------------------------------------------------------------------------------------

-- While another addon leads, Polestar is there for its data and has no guide open. What was open is written back when the
-- player leaves, so without GuideFusion everything is as it was. Polestar itself remembers the step of a closed guide.
local MAX_OPEN = 6
---@type { tabs: string[], guide: string|nil }|nil
local resting

---@param list any
---@param more string[]
---@return string[]
local function joined(list, more)
    ---@type string[], table<string, boolean>
    local all, has = {}, {}
    for _, ids in ipairs({ type(list) == "table" and list or {}, more }) do
        for _, id in ipairs(ids) do
            if not has[id] and #all < MAX_OPEN then
                has[id] = true
                all[#all + 1] = id
            end
        end
    end
    return all
end

function Polestar.Rest()
    local saved = ask("", "CharState")
    if type(saved) ~= "table" or not currentGuide() then
        return
    end
    resting = { tabs = joined(saved.tabs, resting and resting.tabs or {}), guide = saved.guide }
    for _ = 1, MAX_OPEN do
        if not currentGuide() then
            break
        end
        ask("Engine", "SetGuide", nil)
    end
end

--- Writes back what was open.
function Polestar.Wake()
    local saved = ask("", "CharState")
    if not resting or type(saved) ~= "table" then
        return
    end
    saved.tabs = joined(saved.tabs, resting.tabs)
    if not saved.guide then
        saved.guide = resting.guide
        for i, id in ipairs(saved.tabs) do
            saved.activeTab = id == resting.guide and i or saved.activeTab
        end
    end
end

local leaving = CreateFrame("Frame")
leaving:RegisterEvent("PLAYER_LOGOUT")
leaving:SetScript("OnEvent", Polestar.Wake)

-- The way ------------------------------------------------------------------------------------

---@param place table  map, x and y from 0 to 100, f "e" for the map as it was in the old world
---@return GFPathPoint|nil
---@return number|nil x  0..1
---@return number|nil y  0..1
local function locate(place)
    local map, x, y = place.map, place.x, place.y
    if type(map) ~= "number" or type(x) ~= "number" or type(y) ~= "number" then
        return nil, nil, nil
    end
    -- Its x goes north, here x goes west like in HereBeDragons.
    local instance, north, west = ask("Compat", "MapToWorld", map, x, y, place.f)
    if type(instance) ~= "number" or not (north and west) then
        return nil, nil, nil
    end
    x, y = x / 100, y / 100
    if place.f then
        x, y = ns.World.Library():GetZoneCoordinatesFromWorld(west, north, map, true)
    end
    return { wx = west, wy = north, instance = instance }, x, y
end

---@param list any
---@return table[]
local function each(list)
    return type(list) == "table" and list or {}
end

--- Whoever is nearest, where a step can be done with several people.
---@param goal table
---@param who table
---@param from GFPathPoint|nil
---@return table
local function placeOf(goal, who, from)
    if goal.map or not goal.candidates then
        return goal
    end
    ---@type table|nil, number
    local best, distance = nil, math.huge
    for _, candidate in ipairs(each(goal.candidates)) do
        local fits = ask("Guides", "CandidateMatches", candidate, who)
        local point = fits and locate(candidate)
        local yards = point and from and ns.Journey.Distance(from, point) or point and 1e6
        if yards and yards < distance then
            best, distance = candidate, yards
        end
    end
    return best or goal
end

---@param name any
---@return string|nil
local function dungeonName(name)
    return DUNGEONS[name] and (C_Map.GetAreaInfo(DUNGEONS[name]) or name) or nil
end

---@param goal table
---@return string|nil
local function questName(goal)
    return type(goal.quest) == "number" and ns.QuestData.Name(goal.quest) or goal.title
end

--- What a goal asks for, read from the guide itself. Only the running guide has better texts.
---@param goal table
---@return string|nil
local function plainText(goal)
    local L, kind, quest = ns.L, goal.t, questName(goal)
    local person = goal.npcName or goal.objName or goal.location
    if kind == "accept" and quest then
        return L.OWN_ACCEPT:format(quest)
    elseif kind == "turnin" and quest then
        return L.OWN_TURNIN:format(quest)
    elseif kind == "kill" and goal.target then
        return L.OWN_KILL:format(goal.target)
    elseif (kind == "collect" or kind == "buy") and goal.itemName then
        return L.OWN_GET:format(goal.itemName)
    elseif kind == "level" and goal.level then
        return L.OWN_LEVEL:format(goal.level)
    elseif kind == "talk" and person then
        return L.OWN_TALK:format(person)
    elseif kind == "use" and goal.itemName then
        return L.OWN_USE_ITEM:format(goal.itemName)
    elseif kind == "interact" and person then
        return L.OWN_USE:format(person)
    elseif kind == "complete" and quest then
        return L.OWN_COMPLETE:format(quest)
    end
    local text = clean(goal.text)
    return text ~= "" and text or person
end

---@param step table
---@return boolean isOpen   the plan can count on it
---@return string|nil dungeon  only if the character goes there
local function readConditions(step)
    local isOpen, dungeon = true, nil
    for _, condition in ipairs(each(step.when)) do
        if ALTERNATIVES[condition.k] and not condition.neg then
            isOpen = false
        elseif condition.k == "dungeon" and not condition.neg then
            dungeon = dungeonName(condition.name)
        end
    end
    return isOpen, dungeon
end

---@param ref GFGuideRef
---@param guide table
---@param steps table[]
---@return GFChapter
local function readSteps(ref, guide, steps)
    local who = ask("Compat", "GetPlayerInfo") or {}
    ---@type GFChapter
    local chapter = {
        ref = ref, name = ref.name, nodes = {}, dungeons = {}, skippedDungeons = {},
        steps = ask("Engine", "StepTotalOf", guide) or #steps, quests = 0, questIds = {}, goals = {},
    }
    local nodes = chapter.nodes
    ---@type table<any, boolean>
    local seen = {}
    ---@type GFTravelMode
    local mode = "walk"

    ---@param list string[]
    ---@param name string
    local function note(list, name)
        if not seen[name] then
            seen[name] = true
            list[#list + 1] = name
        end
    end

    ---@param step table
    ---@param number number
    ---@param isPassage boolean  only on the way to the next step
    local function readStep(step, number, isPassage)
        ---@type string[], GFNode|nil
        local lines, best = { clean(step.title) ~= "" and clean(step.title) or nil }, nil
        local first = #nodes + 1
        for _, goal in ipairs(each(step.goals)) do
            if ask("Guides", "Matches", goal.only, who) then
                local kind = not isPassage and KINDS[goal.t] or "path"
                local text = plainText(goal)
                lines[#lines + 1] = text
                if goal.t == "turnin" and type(goal.quest) == "number" and not seen[goal.quest] then
                    seen[goal.quest] = true
                    chapter.questIds[#chapter.questIds + 1] = goal.quest
                elseif goal.t == "level" and type(goal.level) == "number" then
                    chapter.goals[#chapter.goals + 1] = { after = #chapter.questIds, level = goal.level }
                end
                mode = MODES[goal.t] or mode
                local flight = goal.t == "fly" and ns.FlightPoints[goal.node]
                local spot = not flight and placeOf(goal, who, nodes[#nodes])
                local point, x, y
                if spot then
                    point, x, y = locate(spot)
                end
                local dungeon = goal.t == "enter" and dungeonName(goal.location)
                if dungeon then
                    note(chapter.dungeons, dungeon)
                    kind = "dungeon"
                end
                local last = nodes[#nodes]
                if point and last and #nodes >= first and last.wx == point.wx and last.wy == point.wy then
                    if PRIORITY[kind] > PRIORITY[last.kind] then
                        last.kind, last.title, last.dungeon = kind, text, dungeon or nil
                    end
                elseif point then
                    nodes[#nodes + 1] = {
                        map = spot.map, x = x, y = y, wx = point.wx, wy = point.wy, instance = point.instance,
                        mode = mode, kind = kind, step = number, chapter = 1, title = text, dungeon = dungeon or nil,
                    }
                    mode = "walk"
                end
            end
        end
        best = nodes[#nodes]
        if best and #nodes >= first and not isPassage then
            best.text = table.concat(lines, "\n")
        end
    end

    for index, step in ipairs(steps) do
        local number, isHidden = ask("Engine", "StepNumberOf", guide, index)
        local isOpen, dungeon = readConditions(step)
        local isPassage = step.via and ask("Guides", "Matches", step.only, who) or false
        if isHidden and dungeon and not step.along then
            note(chapter.skippedDungeons, dungeon)
        elseif number and isOpen and (not isHidden or isPassage) then
            if dungeon then
                note(chapter.dungeons, dungeon)
            end
            readStep(step, number, isPassage and true or false)
        end
    end
    chapter.quests = #chapter.questIds
    return chapter
end

function Polestar.ReadChapter(ref)
    local guide = ask("Guides", "Get", ref.id)
    if type(guide) ~= "table" then
        return nil, ref.name
    end
    -- Polestar reads most steps only when they are needed and forgets them again.
    local steps, isFresh = ask("Guides", "Peek", ref.id)
    local ok, result = pcall(readSteps, ref, guide, each(steps))
    ask("Guides", "Unpeek", ref.id, isFresh)
    if not ok then
        return nil, tostring(result)
    end
    return result, nil
end

function Polestar.GetNext(ref)
    local id = ask("Engine", "NextGuide", ref.id)
    local guide = id and ask("Guides", "Get", id)
    return type(guide) == "table" and makeRef(guide, choices()) or nil
end

--- Where Polestar's own arrow would point: it knows the best of several places.
---@return GFNode|nil
function Polestar.GetAim()
    local guide, goal = currentGuide(), ask("Engine", "GetWaypoint")
    if not guide or type(goal) ~= "table" or MODES[goal.kind] then
        return nil
    end
    local point, x, y = locate(goal)
    if not point then
        return nil
    end
    local text = clean(goal.label)
    return {
        map = goal.map, x = x, y = y, wx = point.wx, wy = point.wy, instance = point.instance,
        mode = "walk", kind = KINDS[goal.kind] or "path", step = currentNumber(guide), chapter = 1,
        title = text ~= "" and text or nil, text = text ~= "" and text or nil,
    }
end

--- Whether two aims are one and the same for somebody who walks there.
---@param a GFNode|nil
---@param b GFNode|nil
---@return boolean
function Polestar.IsSameAim(a, b)
    if not (a and b) then
        return a == b
    end
    local yards = ns.Journey.Distance(a, b)
    return a.step == b.step and a.title == b.title and yards ~= nil and yards < SAME_SPOT_YARDS
end

-- Following a guide --------------------------------------------------------------------------

--- Polestar keeps a record of the guides that are done.
function Polestar.HasEnded(ref)
    local state = ask("", "CharState")
    local ended = type(state) == "table" and state.guideDone
    return type(ended) == "table" and ended[ref.id] == true
end

function Polestar.Activate(ref)
    if not getAddon() then
        return false, ns.L.POLESTAR_MISMATCH
    end
    if not ask("Guides", "Get", ref.id) or ask("Engine", "SetGuide", ref.id) == false then
        return false, ns.L.GUIDE_GONE
    end
    return true, nil
end

---@type table<number, { view: table|false, till: number }>
local views = {}

--- Calls back a moment later: Polestar is still in the middle of its own work.
---@param messages string[]
---@param callback fun()
local function listen(messages, callback)
    local isPending = false
    for _, message in ipairs(messages) do
        ask("", "On", message, function()
            views, knownChoices = {}, nil
            if not isPending then
                isPending = true
                C_Timer.After(0, function()
                    isPending = false
                    callback()
                end)
            end
        end)
    end
end

function Polestar.OnGuideChanged(callback)
    listen({ "GUIDE_CHANGED" }, callback)
end

function Polestar.OnStepChanged(callback)
    listen({ "STEP_CHANGED", "WAYPOINT_CHANGED" }, callback)
    listen({ "STEP_UPDATED", "GUIDES_REGISTERED", "PACKS_CHANGED" }, function() listed = nil end)
end

---@param index number  place in the guide
---@return table|nil
local function viewOf(index)
    local kept = views[index]
    if not kept or kept.till < GetTime() then
        local view = ask("Engine", "GetStepView", index, true)
        kept = { view = type(view) == "table" and view or false, till = GetTime() + VIEW_SECONDS }
        views[index] = kept
    end
    return kept.view or nil
end

--- "Kill Kobold Vermin  3/8", an objective of the quest log per line.
---@param goal table  as Polestar shows it
---@return string|nil
local function goalText(goal)
    ---@type string[]
    local parts = {}
    for i, objective in ipairs(each(goal.objectiveLines)) do
        local wanted = type(objective.max) == "number" and objective.max > 0
        parts[i] = clean(objective.text) .. (wanted and ("  %d/%d"):format(objective.cur or 0, objective.max) or "")
    end
    if #parts > 0 then
        return table.concat(parts, "\n")
    end
    local text = clean(ask("UI", "PlainGoalText", goal) or goal.text)
    if text == "" then
        text = strtrim(clean(goal.verb) .. " " .. clean(goal.subject))
    end
    local progress = goal.progress
    if type(progress) == "table" and progress.kind == "count" and type(progress.max) == "number" and progress.max > 1 then
        text = text .. ("  %d/%d"):format(progress.cur or 0, progress.max)
    end
    return text ~= "" and text or nil
end

---@param goal table
---@return GFNode|table|nil
local function signOf(goal)
    local kind = KINDS[goal.t]
    return kind and { kind = kind, mode = MODES[goal.t] or "walk" } or nil
end

---@param goals table[]
---@param step number|nil  place in the guide, else each goal knows its own
---@return GFStepLine[]
local function linesOf(goals, step)
    ---@type GFStepLine[]
    local lines = {}
    for _, goal in ipairs(each(goals)) do
        local text = goal.status ~= "na" and goalText(goal)
        if text then
            local isDone, at = goal.status == "done" or goal.status == "skipped", step or goal.step
            lines[#lines + 1] = {
                text = text, sign = signOf(goal), icon = ICONS[goal.t], isDone = isDone,
                quest = goal.objectiveLines and questName(goal) or nil,
                questId = goal.objectiveLines and type(goal.quest) == "number" and goal.quest or nil, isHint = goal.t == "note" or nil,
                Toggle = goal.tickable and function(isTicked)
                    if isTicked ~= isDone then
                        ask("Engine", "ToggleGoal", at, goal.index)
                    end
                end or nil,
            }
            local advice = not isDone and clean(goal.note) or ""
            if advice ~= "" and advice ~= text then
                lines[#lines + 1] = { text = advice, isHint = true, isDone = false }
            end
        end
    end
    return lines
end

---@param guide table
---@return GFActiveStep[]
local function activeSteps(guide)
    ---@type GFActiveStep[]
    local steps = {}
    local index = ask("Engine", "GetStepIndex")
    local view = index and viewOf(index)
    if not view then
        return { { index = nil, isMain = true, lines = { { text = ns.L.GUIDE_OVER, icon = "done", isDone = false } } } }
    end
    local lines = linesOf(view.goals, index)
    local title, advice = clean(view.title), clean(view.note)
    if #lines == 0 then
        lines[1] = { text = title ~= "" and title or ns.L.STEP_SILENT, icon = "waypoint", isDone = false }
    end
    if advice ~= "" then
        lines[#lines + 1] = { text = advice, isHint = true, isDone = false }
    end
    steps[1] = { index = currentNumber(guide), isMain = true, lines = lines }
    for _, along in ipairs(each(ask("Engine", "GetAlong"))) do
        local others = linesOf(along.goals)
        if #others > 0 and #steps <= MAX_ALONGSIDE then
            steps[#steps + 1] = { index = nil, isMain = false, lines = others }
        end
    end
    return steps
end

function Polestar.GetState(ahead)
    local guide = currentGuide()
    if not guide then
        return nil
    end
    local index, live = ask("Engine", "GetStepIndex"), ask("Engine", "GetLiveStep")
    local known, number = numbersOf(guide), currentNumber(guide)
    ---@type string[]
    local following = {}
    for next = number + 1, #known.list do
        if #following >= ahead or not index then
            break
        end
        if not ask("Engine", "StepPasses", known.indices[next]) then
            local lines = Polestar.GetStepLines(next)
            following[#following + 1] = lines[1] and lines[1].text:gsub("|T.-|t", ""):gsub("%s*\n%s*", "  ") or nil
        end
    end
    local view = index and viewOf(index)
    ---@type number|nil
    local map
    for _, goal in ipairs(view and each(view.goals) or {}) do
        map = map or type(goal.map) == "number" and goal.map or nil
    end
    local isLooking = index and live and index ~= live
    return {
        name = makeRef(guide, "").name, step = number, total = #known.list, steps = activeSteps(guide),
        following = following, map = map,
        problem = isLooking and ns.L.POLESTAR_LOOKING:format((ask("Engine", "StepNumberOf", guide, live)) or live) or nil,
        Repair = isLooking and function() ask("Engine", "Goto", live) end or nil,
    }
end

function Polestar.GoToStep(direction)
    ask("Engine", direction > 0 and "Next" or "Prev")
end

function Polestar.SetStep(number)
    local guide = currentGuide()
    local index = guide and numbersOf(guide).indices[number]
    if index then
        ask("Engine", "Goto", index)
    end
end

function Polestar.GetStepList()
    local guide = currentGuide()
    return guide and numbersOf(guide).list or {}
end

function Polestar.GetStepLines(number)
    local Theme, guide = ns.Theme, currentGuide()
    local index = guide and numbersOf(guide).indices[number]
    local view = index and viewOf(index)
    ---@type GFListedLine[]
    local lines = {}
    for _, goal in ipairs(view and each(view.goals) or {}) do
        local text, sign = goal.t ~= "note" and goal.status ~= "na" and goalText(goal), signOf(goal)
        if text then
            lines[#lines + 1] = {
                text = text, icon = sign and Theme.SignName(sign) or ICONS[goal.t] or "dot-small",
                color = sign and select(2, Theme.Sign(sign)) or Theme.colors.muted,
            }
        end
    end
    if #lines == 0 then
        local title = view and clean(view.title) or ""
        lines[1] = { text = title ~= "" and title or "...", color = Theme.colors.muted }
    end
    return lines, index ~= nil and index == ask("Engine", "GetStepIndex")
end

function Polestar.GetStepText(number)
    local lines, isActive = Polestar.GetStepLines(number)
    ---@type string[]
    local texts = {}
    for i, line in ipairs(lines) do
        texts[i] = (line.icon and ns.Theme.InlineMedia(line.icon, line.color) .. " " or "") .. line.text
    end
    return table.concat(texts, "\n"), isActive
end

-- Known flight points and times come from RestedXP or from GuideFusion itself.
function Polestar.GetFlights()
    return {}
end

function Polestar.FlightSeconds()
    return nil
end

function Polestar.GetTimers()
    return {}
end

--- Items to use, and whom to talk to or fight in the current step.
function Polestar.GetButtons()
    ---@type GFActionButton[], GFActionButton[], table<string, boolean>
    local items, people, seen = {}, {}, {}
    local guide, index = currentGuide(), ask("Engine", "GetStepIndex")
    local view = guide and index and viewOf(index)
    for _, goal in ipairs(view and each(view.goals) or {}) do
        if goal.status == "active" or goal.status == "pending" then
            local raw = each(guide.steps[index].goals)[goal.index] or {}
            local id = goal.t == "use" and goal.item or goal.t == "hearth" and HEARTHSTONE or goal.useItem and raw.startItem
            if type(id) == "number" and not seen[id] and C_Item.GetItemSpell(id) and (C_Item.GetItemCount(id) or 0) > 0 then
                seen[id] = true
                items[#items + 1] = ns.Engine.ItemButton(id)
            end
            local name = goal.npcName
            if type(name) == "string" and name ~= "" and not seen[name] then
                seen[name] = true
                people[#people + 1] = ns.Engine.TargetButton(name, goal.t == "kill" and "enemy" or "friend")
            end
        end
    end
    for _, button in ipairs(people) do
        items[#items + 1] = button
    end
    return items
end

-- Its own windows ----------------------------------------------------------------------------

-- What belongs to the running guide. Other pins, like those for flight masters, stay.
local ROUTE_PINS = {
    "nav.target", "nav.route", "nav.goals", "nav.spots", "nav.areas", "nav.goalAreas", "nav.here", "nav.hereAreas",
    "nav.upcoming",
}
-- Offers that sit on the guide window but are frames of their own, and the bar at the world map's foot.
local WINDOW_PARTS = { "PolestarClassToast", "PolestarWhileHereToast", "PolestarMapInfo", "PolestarFlightTimer", "PolestarArcadeOffer",
    "PolestarAuctionBuys" }
-- Its buttons for the step and the one for full bags. The one for rares stays, it has nothing to do with guides.
local STEP_BUTTONS = {
    "PolestarHearthButton", "PolestarQuestItemButton", "PolestarTargetButton", "PolestarTravelButton", "PolestarStepButton",
    "PolestarTargetAnchor", "PolestarBagButton",
}
local hidesPins = false
---@type table<string, table>
local faded = {}

--- Polestar's lines are frames it shows and hides itself, so they are only made transparent.
---@param getter string
---@param isVisible boolean
local function fadeLines(getter, isVisible)
    local frame = ask("RouteLines", getter)
    if faded[getter] and (isVisible or faded[getter] ~= frame) then
        faded[getter]:SetAlpha(1)
        faded[getter] = nil
    end
    if not isVisible and type(frame) == "table" and frame.SetAlpha then
        frame:SetAlpha(0)
        faded[getter] = frame
    end
end

-- What Polestar writes at quests in the log, the tracker and at quest givers: which of its
-- guides use a quest and for which one it is kept. It asks these two functions for it.
local QUEST_NOTES = { QuestGuides = "For", RoutePlan = "KeptFor" }
-- From the start, so nothing is written before the settings are known.
local hidesQuestNotes = true

--- Puts itself in front of the two functions. Without an answer Polestar writes nothing.
local function guardQuestNotes()
    local addon = getAddon()
    for part, name in pairs(QUEST_NOTES) do
        local owner = addon and addon[part]
        local answer = type(owner) == "table" and owner[name]
        if type(answer) == "function" then
            owner[name] = function(...)
                if hidesQuestNotes then
                    return nil
                end
                return answer(...)
            end
        end
    end
end
guardQuestNotes()

-- Polestar's walking maps only serve its arrow and its lines, and take a lot of memory and time.
-- While GuideFusion shows its own, they are not loaded. The addon itself stays switched on.
local WALKS = "Polestar_Nav"
local needsWalks, areWalksHeld = false, false

local function guardWalks()
    local addon = getAddon()
    local data = addon and addon.Data
    local load = type(data) == "table" and data.Pack
    if type(load) ~= "function" then
        return
    end
    data.Pack = function(name, ...)
        if name == WALKS and not needsWalks then
            areWalksHeld = true
            return false, "disabled"
        end
        return load(name, ...)
    end
end
guardWalks()

--- Loads the maps after all once Polestar's arrow or lines are to be seen. It asks for them only
--- once by itself, so its router is handed over here.
---@param isNeeded boolean
local function allowWalks(isNeeded)
    needsWalks = isNeeded
    if not isNeeded or not areWalksHeld or InCombatLockdown() then
        return -- tried again after the fight
    end
    areWalksHeld = false
    ask("Data", "Pack", WALKS)
    local addon, router = getAddon(), rawget(_G, "Polestar_NavEngine")
    if addon and type(addon.Nav) == "table" and not addon.Nav.Path and type(router) == "table"
        and type(router.Find) == "function" and type(router.Cancel) == "function" then
        addon.Nav.Path = router
    end
end

-- Its button beside "Back" in the details of a quest. It has no name, so it is noted when Polestar makes it.
---@type Button|table|nil
local questButton

local function watchQuestButton()
    local addon = getAddon()
    local create = addon and addon.CreateFrameUnder
    if type(create) ~= "function" then
        return
    end
    addon.CreateFrameUnder = function(kind, name, parent, ...)
        local frame = create(kind, name, parent, ...)
        local details = type(QuestMapFrame) == "table" and QuestMapFrame.DetailsFrame
        if kind == "Button" and details and parent == (details.BackFrame or details) then
            questButton = frame
        end
        return frame
    end
end
watchQuestButton()

-- Its mark on the flight map shows where its own route flies, which need not be the way of GuideFusion. Nor does it take
-- a flight by itself: that is up to the switch in GuideFusion.
local hidesFlightMark = true

local function guardFlightMark()
    local addon = getAddon()
    local quality = addon and addon.QoL
    local isOn = type(quality) == "table" and quality.On
    if type(isOn) ~= "function" then
        return
    end
    quality.On = function(key, ...)
        if key == "flightAutoTake" or key == "flightHighlight" and hidesFlightMark then
            return false
        end
        return isOn(key, ...)
    end
end
guardFlightMark()

-- Its sounds belong to windows and an arrow nobody sees, its alerts to its own route: the banner for ships and the
-- tram, which also makes the task bar blink, and its notices in the same place. All go through these functions.
local isSilent = true

---@param owner any
---@param names string[]
local function silence(owner, names)
    for _, name in ipairs(names) do
        local call = type(owner) == "table" and owner[name]
        if type(call) == "function" then
            owner[name] = function(...)
                if isSilent then
                    return false
                end
                return call(...)
            end
        end
    end
end

local function guardAlerts()
    local addon = getAddon()
    if addon then
        silence(addon, { "PlaySound", "PlaySoundFile" })
        silence(type(addon.Nav) == "table" and addon.Nav.alerts, { "Check", "ShowNotice" })
    end
end
guardAlerts()

-- What it says in the chat by itself stays away. Told apart by the file it comes from: what it deleted from the bags, a
-- broken installation and its answers to clicks in the group finder are still told.
---@type string[]
local STILL_TOLD = {
    "/Core/Data.lua", "/QoL/Space.lua", "/Nav/Journey.lua",
    "/GroupFinder/Announce.lua", "/GroupFinder/Door.lua", "/GroupFinder/Comm.lua", "/GroupFinder/UI/",
}
-- So are its answers to a command, some of which take a while.
local ANSWER_SECONDS = 10
local askedAt = -ANSWER_SECONDS

---@return boolean
local function mayTalk()
    if not isSilent or not debugstack or GetTime() - askedAt < ANSWER_SECONDS then
        return true
    end
    local callers = debugstack(3, 4, 0):gsub("\\", "/")
    for _, file in ipairs(STILL_TOLD) do
        if callers:find("/Polestar" .. file, 1, true) then
            return true
        end
    end
    return false
end

--- Whether everybody else in the group sees the progress in GuideFusion.
---@return boolean
local function isGroupCovered()
    for _, member in ipairs(ns.Party.members) do
        if not member.hasAddon then
            return false
        end
    end
    return true
end

-- Its settings that answer differently meanwhile. It writes the progress of quests into the chat of the group, which
-- the group window shows as well, and does so for everybody who has it. Its button in the menu of Esc makes room for
-- the one of GuideFusion.
---@type table<string, fun(): boolean|nil>  nil: as the player has set it
local ANSWERS = {
    -- It goes on with its own guide unseen, and would accept the quests of that one.
    ["behavior.autoAccept"] = function()
        local active = ns.Sources.GetActive()
        if active and active.sourceId ~= Polestar.id then
            return false
        end
        return nil
    end,
    -- What its own guide needs from the auction house, which is not the one the player follows.
    ["qol.auctionBuys"] = function() return false end,
    ["party.chat"] = function() return false end,
    ["party.chatLoot"] = function() return false end,
    ["party.chatHideOthers"] = function() return isGroupCovered() or nil end,
    ["ui.gameMenuButton"] = function() return false end,
}

local function guardChat()
    local addon = getAddon()
    if not addon then
        return
    end
    local say, get, answer = addon.Print, addon.Get, SlashCmdList and SlashCmdList.POLESTAR
    if type(say) == "function" then
        addon.Print = function(...)
            if mayTalk() then
                say(...)
            end
        end
    end
    if type(answer) == "function" then
        SlashCmdList.POLESTAR = function(...)
            askedAt = GetTime()
            return answer(...)
        end
    end
    if type(get) == "function" then
        addon.Get = function(path, ...)
            local own = isSilent and ANSWERS[path]
            local value = own and own()
            if value ~= nil and own then
                return value
            end
            return get(path, ...)
        end
    end
end
guardChat()

--- Only what doubles GuideFusion goes away: search, group finder and everything else stay.
function Polestar.SetVisible(isWindowVisible, isArrowVisible, areButtonsVisible, areWorldPinsVisible, areMinimapPinsVisible)
    if not getAddon() then
        return
    end
    local Stow = ns.Closet.Stow
    Stow(rawget(_G, "PolestarGuideFrame"), isWindowVisible)
    for _, name in ipairs(WINDOW_PARTS) do
        Stow(rawget(_G, name), isWindowVisible)
    end
    Stow(questButton, isWindowVisible)
    hidesQuestNotes, hidesFlightMark, isSilent = not isWindowVisible, not isWindowVisible, not isWindowVisible
    allowWalks(isArrowVisible or areWorldPinsVisible or areMinimapPinsVisible)
    Stow(rawget(_G, "PolestarNavArrow"), isArrowVisible)
    for _, name in ipairs(STEP_BUTTONS) do
        Stow(rawget(_G, name), areButtonsVisible)
    end
    for i = 1, MAX_TARGETS do
        Stow(rawget(_G, "PolestarTargetRow" .. i), areButtonsVisible)
    end
    fadeLines("GetWorldFrame", areWorldPinsVisible)
    fadeLines("GetMinimapFrame", areMinimapPinsVisible)
    -- Its pins know no difference between the maps.
    local shouldHide = not (areWorldPinsVisible or areMinimapPinsVisible)
    if shouldHide or hidesPins then -- hiding again costs nothing and reaches parts that load later
        hidesPins = shouldHide
        for _, name in ipairs(ROUTE_PINS) do
            ask("Pins", "SetLayerVisible", name, not shouldHide)
        end
    end
end

--- Tells the versions of a guide apart, also for others in the group.
---@param id string
---@return string
function Polestar.Version(id)
    local addon, guide = getAddon(), ask("Guides", "Get", id)
    return tostring(addon and addon.version) .. ":" .. tostring(type(guide) == "table" and guide.version)
end

-- For the second half of the adapter, which takes steps over.
Polestar.Access = {
    Ask = ask, Clean = clean, Each = each, Locate = locate, PlaceOf = placeOf, PlainText = plainText,
    DungeonName = dungeonName, DUNGEONS = DUNGEONS, CurrentGuide = currentGuide, NumbersOf = numbersOf, NumberNow = currentNumber,
}

ns.Polestar = Polestar
ns.Sources.Register(Polestar)
