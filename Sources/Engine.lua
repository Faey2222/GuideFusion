local _, ns = ...

-- Runs GuideFusion's own guides when RestedXP is not installed. It answers to the same calls
-- as RestedXP, as far as the adapters in this folder use them, so everything else stays the
-- same. With RestedXP it does nothing. It has no guides of its own: only routes made by the
-- player, from QuestieDB or DungeonJournal, are ever added.
---@class GFEngine
---@field currentGuide table|nil
local Engine = {
    isOwn = true,
    ---@type table<string, table>
    guides = {},
    ---@type table<string, string[]>
    guideList = {},
    ---@type table<string, function>
    functions = {},
    emptyGuide = { empty = true },
    RXPFrame = { activeSteps = {} },
}
ns.Engine = Engine

local TICK_SECONDS = 0.5
local SOON_SECONDS = 0.1
local ARRIVE_YARDS = 20
local HEARTHSTONE = 8690

---@type table<string, fun()[]>
local listeners = { guide = {}, step = {} }
local position = 1
---@type number|nil  a finished step the player went back to: it stays until they go on
local held
local hasEnded, isRunning, isPending = false, false, false
---@type table<number, boolean>  the game marks quests as turned in a little late
local justTurnedIn = {}

--- Whether RestedXP is missing, so that this has to run the guides.
---@return boolean
function Engine.IsActive()
    return _G.RXP == nil
end

---@param event "guide"|"step"
---@param callback fun()
function Engine.On(event, callback)
    table.insert(listeners[event], callback)
end

---@param event "guide"|"step"
local function tell(event)
    for _, callback in ipairs(listeners[event]) do
        callback()
    end
end

-- What the character has done ----------------------------------------------------------------

---@param id number
---@return boolean
function Engine.IsQuestTurnedIn(id)
    return justTurnedIn[id] or ns.Plain(C_QuestLog.IsQuestFlaggedCompleted(id)) == true
end

---@param id number
---@return boolean
function Engine.IsOnQuest(id)
    return ns.Plain(C_QuestLog.IsOnQuest(id)) == true
end

---@param id number
---@return table[]
local function objectivesOf(id)
    local objectives = C_QuestLog.GetQuestObjectives(id)
    return type(objectives) == "table" and objectives or {}
end

--- Ready to be turned in.
---@param id number
---@return boolean
function Engine.IsQuestComplete(id)
    if not Engine.IsOnQuest(id) then
        return false
    end
    if C_QuestLog.IsComplete and ns.Plain(C_QuestLog.IsComplete(id)) == true then
        return true
    end
    local objectives = objectivesOf(id)
    for _, objective in ipairs(objectives) do
        if ns.Plain(objective.finished) ~= true then
            return false
        end
    end
    return #objectives > 0
end

---@param id number
---@return string|nil
function Engine.GetQuestName(id)
    return ns.QuestData.Name(id) or ns.Plain(C_QuestLog.GetTitleForQuestID(id))
end

---@param tag string
---@return string|nil
function Engine.GetDungeonName(tag)
    return ns.QuestData.DungeonName(tag)
end

-- Lines of a step ----------------------------------------------------------------------------

---@param element table
---@return boolean
local function hasArrived(element)
    local player = ns.Trip.PlayerPoint()
    local yards = player and element.wx and ns.Journey.Distance(player, element)
    local radius = tonumber(element.radius) or 0
    return yards ~= nil and yards <= (radius > 0 and radius or ARRIVE_YARDS)
end

--- Inside the dungeon a step leads to. Wings have names of their own, so any dungeon counts.
---@param step table
---@return boolean
local function isInside(step)
    local isIn, kind = IsInInstance()
    return step.gfdungeon ~= nil and isIn == true and kind == "party"
end

---@param name string|number
---@return boolean
local function isInArea(name)
    local wanted = type(name) == "number" and C_Map.GetAreaInfo(name) or name
    return wanted == ns.Plain(GetSubZoneText()) or wanted == ns.Plain(GetRealZoneText()) or wanted == ns.Plain(GetZoneText())
end

---@param id number
---@return number
local function countOf(id)
    return ns.Plain(C_Item.GetItemCount(id)) or 0
end

--- Lines whose state the game knows. All others with a text are ticked off by the player.
---@type table<string, fun(element: table, step: table): boolean>
local CHECKS = {
    accept = function(element)
        return Engine.IsOnQuest(element.questId) or Engine.IsQuestTurnedIn(element.questId)
    end,
    turnin = function(element) return Engine.IsQuestTurnedIn(element.questId) end,
    complete = function(element)
        if Engine.IsQuestTurnedIn(element.questId) or Engine.IsQuestComplete(element.questId) then
            return true
        end
        local objective = Engine.IsOnQuest(element.questId) and objectivesOf(element.questId)[element.obj]
        return objective and ns.Plain(objective.finished) == true or false
    end,
    collect = function(element)
        return type(element.id) == "number" and countOf(element.id) >= (tonumber(element.qty) or 1)
    end,
    xp = function(element)
        local level, wanted = UnitLevel("player"), tonumber(element.level) or 0
        local points = math.max(0, tonumber(element.xp) or 0)
        if points > 0 and points < 1 then
            points = points * (ns.Plain(UnitXPMax("player")) or 0)
        end
        return level > wanted or level == wanted and (ns.Plain(UnitXP("player")) or 0) >= points
    end,
    ["goto"] = function(element, step) return hasArrived(element) or isInside(step) end,
    subzone = function(element, step) return isInArea(element.map) or isInside(step) end,
    zone = function(element)
        return type(element.map) == "number" and C_Map.GetBestMapForUnit("player") == element.map
    end,
    fly = function() return ns.Plain(UnitOnTaxi("player")) == true end,
}

--- What has to be done before a step is over.
---@param element table
---@return boolean
local function isTask(element)
    if element.textOnly or element.optional then
        return false
    end
    return CHECKS[element.tag] ~= nil or type(element.text) == "string" and strtrim(element.text) ~= ""
end

---@param element table
local function describeItem(element)
    if element.tag ~= "collect" or type(element.id) ~= "number" then
        return
    end
    local name = ns.QuestData.Get("Item", element.id, "name") or C_Item.GetItemNameByID(element.id)
    local wanted = tonumber(element.qty) or 1
    element.text = name and ("%s: %d/%d"):format(name, math.min(countOf(element.id), wanted), wanted) or element.text
end

---@type table<string, fun(id: number): boolean>
local CONDITIONS = {
    isOnQuest = Engine.IsOnQuest, isQuestComplete = Engine.IsQuestComplete, isQuestTurnedIn = Engine.IsQuestTurnedIn,
}

--- Whether a step has a condition that none of its quests meets.
---@param step table
---@return boolean
local function isPointless(step)
    for _, element in ipairs(step.elements or {}) do
        local test, isMet = CONDITIONS[element.tag], false
        for _, id in ipairs(test and element.questIds or {}) do
            isMet = isMet or test(id)
        end
        if test and not isMet then
            return true
        end
    end
    return false
end

--- Looks what is done of a step.
---@param step table
local function check(step)
    if isPointless(step) then
        step.completed = true
        return
    end
    local hasTask, isDone = false, true
    ---@type table|nil  where a step without any task leads to
    local goal
    for _, element in ipairs(step.elements or {}) do
        describeItem(element)
        if isTask(element) then
            hasTask = true
            local test = CHECKS[element.tag]
            if test and not element.completed then
                element.completed = test(element, step) or nil
            end
            isDone = isDone and (element.completed or element.skip) and true or false
        elseif element.tag == "goto" and element.arrow and not element.lowPrio then
            goal = element
        end
    end
    if hasTask then
        step.completed = isDone or nil
    else
        step.completed = step.completed or goal and hasArrived(goal) or nil
    end
end

-- Order of the steps -------------------------------------------------------------------------

---@param step table
---@return boolean
local function runsAlongside(step)
    return step.completewith ~= nil or step.sticky ~= nil
end

--- Until which step one that runs alongside is shown.
---@param steps table[]
---@param index number
---@return number
local function lastOf(steps, index)
    local label = steps[index].completewith
    for i = index + 1, #steps do
        if label == "next" and not runsAlongside(steps[i]) or label ~= nil and steps[i].label == label then
            return i
        end
    end
    return label and index or #steps
end

---@param guide table
local function activate(guide)
    ---@type table[]
    local active = {}
    for i, step in ipairs(guide.steps) do
        step.index = i
        step.active = i == position or i < position and runsAlongside(step) and not step.completed
            and lastOf(guide.steps, i) >= position or nil
        if step.active then
            active[#active + 1] = step
        end
    end
    Engine.RXPFrame.activeSteps = active
end

---@param key string
---@param guide table
---@param index number
local function store(key, guide, index)
    GuideFusionRoutes = GuideFusionRoutes or {}
    GuideFusionRoutes.progress = GuideFusionRoutes.progress or {}
    local step = guide.steps[index]
    GuideFusionRoutes.progress[key] = step and step.stepId or nil
end

--- Step the player had reached. The number of a step stays the same when a route is adapted.
---@param guide table
---@return number
local function stored(guide)
    local id = GuideFusionRoutes and GuideFusionRoutes.progress and GuideFusionRoutes.progress[guide.key]
    for i, step in ipairs(id and guide.steps or {}) do
        if step.stepId == id then
            return i
        end
    end
    return 1
end

--- Goes on as far as everything is done.
local function advance()
    local guide = Engine.currentGuide
    if not guide or guide.empty then
        return
    end
    local steps, before = guide.steps, position
    for _, step in ipairs(Engine.RXPFrame.activeSteps) do
        check(step)
    end
    while steps[position] and position ~= held do
        check(steps[position])
        if not (steps[position].completed or runsAlongside(steps[position])) then
            break
        end
        position = position + 1
    end
    if position > #steps then
        local following = guide.next and Engine.ResolveNextGuide(guide, guide.next)
        if following then
            Engine.SaveGuideProgress(following, 1)
            Engine:LoadGuide(following)
            return
        end
        position = #steps
        if not hasEnded then
            hasEnded = true
            ns.Settings.PlaySound("finished")
        end
    end
    activate(guide)
    if position ~= before then
        store(guide.key, guide, position)
        tell("step")
    end
end

--- Many events come at once, one look afterwards is enough.
local function advanceSoon()
    if not isPending and Engine.currentGuide then
        isPending = true
        C_Timer.After(SOON_SECONDS, function()
            isPending = false
            advance()
        end)
    end
end

--- Something happened that finishes lines of a kind, for example a new flight path.
---@param tag string
local function signal(tag)
    for _, step in ipairs(Engine.RXPFrame.activeSteps) do
        for _, element in ipairs(step.elements or {}) do
            if element.tag == tag and not element.textOnly then
                element.completed = true
            end
        end
    end
    advanceSoon()
end

local EVENTS = {
    "QUEST_LOG_UPDATE", "QUEST_ACCEPTED", "QUEST_TURNED_IN", "BAG_UPDATE_DELAYED", "PLAYER_LEVEL_UP",
    "ZONE_CHANGED", "ZONE_CHANGED_INDOORS", "ZONE_CHANGED_NEW_AREA", "PLAYER_ENTERING_WORLD",
    "HEARTHSTONE_BOUND", "TAXIMAP_OPENED", "TRAINER_CLOSED", "UNIT_SPELLCAST_SUCCEEDED",
}

---@param event string
---@param ... any
function Engine.OnEvent(event, ...)
    if event == "QUEST_TURNED_IN" then
        justTurnedIn[(...)] = true
    elseif event == "HEARTHSTONE_BOUND" then
        signal("home")
    elseif event == "TAXIMAP_OPENED" then
        signal("fp")
    elseif event == "TRAINER_CLOSED" then
        signal("trainer")
    elseif event == "UNIT_SPELLCAST_SUCCEEDED" then
        local unit, _, spell = ...
        if ns.Plain(unit) == "player" and ns.Plain(spell) == HEARTHSTONE then
            signal("hs")
        end
        return
    end
    advanceSoon()
end

--- Begins to watch the game with the first guide.
local function run()
    if isRunning then
        return
    end
    isRunning = true
    local frame = CreateFrame("Frame")
    for _, event in ipairs(EVENTS) do
        frame:RegisterEvent(event)
    end
    frame:SetScript("OnEvent", function(_, event, ...) Engine.OnEvent(event, ...) end)
    C_Timer.NewTicker(TICK_SECONDS, advance) -- places and levels
end

-- Guides -------------------------------------------------------------------------------------

---@param guide table
---@return string
function Engine.BuildGuideKey(guide)
    return guide.group .. "||" .. guide.name
end

---@param guide table
function Engine.AddGuide(guide)
    guide.key = guide.key or Engine.BuildGuideKey(guide)
    Engine.guides[guide.key] = guide
    Engine.guideList[guide.group] = Engine.guideList[guide.group] or {}
    table.insert(Engine.guideList[guide.group], guide.key)
end

---@return boolean
function Engine.IsGuideActive()
    return true
end

---@return boolean
function Engine.IsStepShown()
    return true
end

---@param guide table|nil
---@return table|nil
function Engine:FetchGuide(guide)
    return guide
end

---@param guide table
---@return { steps: table[], tips: table[] }
function Engine.ProcessGuideTable(guide)
    return { steps = guide.steps, tips = {} }
end

---@param guide table
---@param name string
---@return table|nil
function Engine.ResolveNextGuide(guide, name)
    return Engine.guides[guide.group .. "||" .. name]
end

---@return number
function Engine.GetGuideProgress()
    return position
end

---@param guide table
---@param index number
function Engine.SaveGuideProgress(guide, index)
    store(guide.key, guide, index)
end

---@param guide table
function Engine:LoadGuide(guide)
    held, hasEnded = nil, false
    Engine.currentGuide, Engine.RXPFrame.activeSteps = guide, {}
    if guide.empty then
        position = 1
        tell("guide")
        return
    end
    for _, step in ipairs(guide.steps) do
        step.completed, step.active = nil, nil
        for _, element in ipairs(step.elements or {}) do
            element.completed, element.skip = nil, nil
            describeItem(element)
        end
    end
    position = stored(guide)
    activate(guide)
    run()
    tell("guide")
    advance()
    tell("step")
end

--- The player goes to a step. One that is done already stays, or going back would do nothing.
---@param index number
function Engine.SetStep(index)
    local guide = Engine.currentGuide
    if not guide or guide.empty then
        return
    end
    position, held, hasEnded = index, nil, index > #guide.steps and hasEnded
    local step = guide.steps[index]
    if step then
        check(step)
        held = (step.completed or runsAlongside(step)) and index or nil
        store(guide.key, guide, index)
    end
    activate(guide)
    advance()
    tell("step")
end

--- The player ticks off a line, or takes that back.
---@param button table
function Engine.ActiveStepElementPostClick(button)
    local element = button:GetParent().element
    element.skip = button:GetChecked() and true or nil
    held = nil
    advance()
end

-- Making steps -------------------------------------------------------------------------------

---@param element table
---@return table
local function withPlace(element)
    element.wx, element.wy, element.instance = ns.Geo.ToWorld(element.zone, element.x / 100, element.y / 100)
    return element
end

---@param text string|nil
---@return string[]
local function split(text)
    ---@type string[]
    local parts = {}
    for part in ((text or "") .. ","):gmatch("(.-),") do
        parts[#parts + 1] = strtrim(part)
    end
    return parts
end

---@param tag string
---@param values string[]
---@return table
local function conditionOf(tag, values)
    local ids = {}
    for i, value in ipairs(values) do
        ids[i] = tonumber(value)
    end
    return { tag = tag, questIds = ids, textOnly = true }
end

--- The commands GuideFusion writes for its own steps.
---@type table<string, fun(values: string[], text: string|nil): table>
local COMMANDS = {
    ["goto"] = function(values, text)
        local radius = tonumber(values[4])
        return withPlace({
            tag = "goto", zone = tonumber(values[1]), x = tonumber(values[2]), y = tonumber(values[3]),
            arrow = true, lowPrio = radius == 0 or nil, radius = radius and radius > 0 and radius or nil,
            text = text, textOnly = not text or nil,
        })
    end,
    subzone = function(values, text)
        return { tag = "subzone", map = C_Map.GetAreaInfo(tonumber(values[1])), text = text, flags = 0 }
    end,
    xp = function(values, text) return { tag = "xp", level = tonumber(values[1]), xp = 0, text = text } end,
    accept = function(values, text) return { tag = "accept", questId = tonumber(values[1]), text = text } end,
    turnin = function(values, text) return { tag = "turnin", questId = tonumber(values[1]), text = text } end,
    complete = function(values)
        return { tag = "complete", questId = tonumber(values[1]), obj = tonumber(values[2]), text = " " }
    end,
    collect = function(values)
        local id = tonumber(values[1])
        return { tag = "collect", id = id, ids = { id }, qty = tonumber(values[2]), text = " " }
    end,
    fp = function(_, text) return { tag = "fp", text = text } end,
    home = function(_, text) return { tag = "home", text = text } end,
    trainer = function(_, text) return { tag = "trainer", text = text } end,
    use = function(values) return { tag = "use", item = tonumber(values[1]), textOnly = true } end,
    isOnQuest = function(values) return conditionOf("isOnQuest", values) end,
    isQuestComplete = function(values) return conditionOf("isQuestComplete", values) end,
    isQuestTurnedIn = function(values) return conditionOf("isQuestTurnedIn", values) end,
    target = function(values) return { tag = "target", targets = { table.concat(values, ", ") }, textOnly = true } end,
    mob = function(values) return { tag = "mob", mobs = { table.concat(values, ", ") }, textOnly = true } end,
}

--- Reads steps written by the adapter. Each keeps its lines, so RestedXP can take it over later.
---@param text string
---@return { steps: table[] }
function Engine.ParseGuide(text)
    ---@type table[]
    local steps = {}
    ---@type table|nil, string[]
    local step, lines = nil, {}
    for line in text:gmatch("[^\n]+") do
        if line == "step" then
            step, lines = { elements = {}, stepId = #steps + 1 }, {}
            steps[#steps + 1] = step
        end
        if step then
            lines[#lines + 1] = line
            step.gfsource = table.concat(lines, "\n")
            local command, values, note = line:match("^%.(%a+)%s+(.-)%s*>>(.*)$")
            if not command then
                command, values = line:match("^%.(%a+)%s+(.*)$")
            end
            if command and COMMANDS[command] then
                step.elements[#step.elements + 1] = COMMANDS[command](split(values), note)
            elseif line:sub(1, 2) == ">>" then
                step.elements[#step.elements + 1] = { text = line:sub(3), textOnly = true }
            end
            step.gfdungeon = line:match("^#gfdungeon (.+)$") or step.gfdungeon
            step.label = line:match("^#label (.+)$") or step.label
            step.completewith = line:match("^#completewith (.+)$") or step.completewith
        end
    end
    return { steps = steps }
end

--- Stands for a function of RestedXP in a stored step, so that it is still there when the
--- route is saved again.
---@param name string
---@return function
function Engine.Placeholder(name)
    Engine.functions[name] = Engine.functions[name] or function() end
    return Engine.functions[name]
end

-- Buttons ------------------------------------------------------------------------------------

---@param name string
---@param kind GFActionKind
---@return GFActionButton
function Engine.TargetButton(name, kind)
    local own = ns.Names.Local(name) or name
    return {
        kind = kind, id = own, name = own,
        attributes = { type = "macro", macrotext = "/cleartarget\n/targetexact " .. own },
    }
end

---@param id number
---@return GFActionButton
function Engine.ItemButton(id)
    return {
        kind = "use", id = tostring(id), name = C_Item.GetItemNameByID(id) or "", icon = C_Item.GetItemIconByID(id),
        attributes = { type = "item", item = "item:" .. id },
        AddTip = function(tooltip) tooltip:SetItemByID(id) end,
        GetCooldown = function()
            local start, duration = C_Item.GetItemCooldown(id)
            return ns.Plain(start), ns.Plain(duration)
        end,
    }
end

--- Usable items of the quests at hand, and whom to talk to or fight.
---@return GFActionButton[]
function Engine.GetButtons()
    ---@type GFActionButton[], GFActionButton[], table<string, boolean>
    local items, people, seen = {}, {}, {}
    ---@param list GFActionButton[]
    ---@param key string
    ---@param make fun(): GFActionButton
    local function add(list, key, make)
        if not seen[key] then
            seen[key] = true
            list[#list + 1] = make()
        end
    end
    for _, step in ipairs(Engine.RXPFrame.activeSteps) do
        for _, element in ipairs(step.elements or {}) do
            for _, name in ipairs(element.targets or {}) do
                add(people, name, function() return Engine.TargetButton(name, "friend") end)
            end
            for _, name in ipairs(element.mobs or {}) do
                add(people, name, function() return Engine.TargetButton(name, "enemy") end)
            end
            local id = element.tag == "complete" and ns.QuestData.Get("Quest", element.questId, "sourceItemId")
                or element.tag == "use" and element.item
            if type(id) == "number" and id > 0 and countOf(id) > 0 and C_Item.GetItemSpell(id) then
                add(items, "item" .. id, function() return Engine.ItemButton(id) end)
            end
        end
    end
    for _, button in ipairs(people) do
        items[#items + 1] = button
    end
    return items
end
