local _, ns = ...

-- The only file that knows RestedXP internals. Without RestedXP it talks to Sources/Engine.lua,
-- which answers to the same calls. It reads guides RestedXP has
-- already loaded and calls the same functions RestedXP's own menu uses.
-- It never touches import strings, keys or saved guide data.

---@class GFRestedXPSource: GFSource
local RestedXP = { id = "restedxp", title = "RestedXP" }

local REQUIRED_FUNCTIONS = {
    "FetchGuide", "ProcessGuideTable", "LoadGuide", "IsStepShown", "IsGuideActive",
}

-- Tags understood by RestedXP's GetDungeonName.
local DUNGEON_TAGS = {
    "RFC", "DM", "WC", "SFK", "BFD", "STOCKS", "GNOMER", "RFK", "SM", "RFD", "ULDA", "ZF",
    "MARA", "ST", "BRD", "DME", "SCHOLO", "STRAT", "LBRS", "HOT", "ROL", "ES", "COD", "TDC",
    "KS", "AP", "BH", "TST",
}

---@type table<string, GFTravelMode>
local TRAVEL_TAGS = { fly = "fly", hs = "hearth", deathskip = "death" }
---@type table<string, boolean>
local WAYPOINT_TAGS = { ["goto"] = true, groundgoto = true, waypoint = true }
---@type table<string, GFNodeKind>
local KIND_TAGS = { accept = "accept", complete = "complete", turnin = "turnin", fly = "travel", hs = "travel" }
---@type table<GFNodeKind, number>
local KIND_PRIORITY = { path = 0, travel = 1, complete = 2, accept = 3, turnin = 4, dungeon = 5 }

---@return table|nil
local function getRXP()
    local rxp = ns.Engine.IsActive() and ns.Engine or _G.RXP
    if type(rxp) ~= "table" or type(rxp.guides) ~= "table" or type(rxp.guideList) ~= "table" then
        return nil
    end
    for _, name in ipairs(REQUIRED_FUNCTIONS) do
        if type(rxp[name]) ~= "function" then
            return nil
        end
    end
    return rxp
end

---@param guide table
---@return string
local function guideId(guide)
    return guide.key or (tostring(guide.group) .. "||" .. tostring(guide.name))
end

--- Class, race, chosen dungeons and versions decide which steps RestedXP shows.
---@param rxp table
---@return string
local function routeSettings(rxp)
    local chosen = {}
    local profile = rxp.settings and rxp.settings.profile
    for tag, isEnabled in pairs(profile and profile.dungeons or {}) do
        if isEnabled then
            chosen[#chosen + 1] = tostring(tag)
        end
    end
    table.sort(chosen)
    local _, class = UnitClass("player")
    local _, race = UnitRace("player")
    return table.concat({ tostring(rxp.release), class or "", race or "", table.concat(chosen, ",") }, ":")
end

---@param guide table
---@param group string|nil
---@param settings string|nil
---@return GFGuideRef
local function makeRef(guide, group, settings)
    return {
        id = guideId(guide),
        sourceId = RestedXP.id,
        name = guide.displayname or guide.name,
        group = ((group or guide.group or ""):gsub("^[%*%+]", "")),
        revision = (settings or "") .. ":" .. tostring(guide.version),
        handle = { group = guide.group, name = guide.name },
    }
end

--- RestedXP replaces guide tables when it parses them, so always look up the live one.
---@param rxp table
---@param ref GFGuideRef
---@return table|nil
local function liveGuide(rxp, ref)
    return rxp.guides[ref.handle.group .. "||" .. ref.handle.name]
end

function RestedXP.IsAvailable()
    return getRXP() ~= nil
end

function RestedXP.GetGuides()
    ---@type GFGuideRef[]
    local refs = {}
    local rxp = getRXP()
    if not rxp then
        return refs
    end
    local settings = routeSettings(rxp)
    for group, entries in pairs(rxp.guideList) do
        for _, index in pairs(entries) do
            local guide = type(index) == "string" and rxp.guides[index]
            if guide and not guide.chapter and rxp.IsGuideActive(guide)
                and (not rxp.IsGuideSelectable or rxp.IsGuideSelectable(guide)) then
                refs[#refs + 1] = makeRef(guide, group, settings)
            end
        end
    end
    table.sort(refs, function(a, b)
        if a.group ~= b.group then
            return a.group < b.group
        end
        return a.handle.name < b.handle.name
    end)
    return refs
end

function RestedXP.GetActive()
    local rxp = getRXP()
    local guide = rxp and rxp.currentGuide
    if not guide or guide.empty then
        return nil, nil
    end
    local step
    if type(rxp.GetGuideProgress) == "function" then
        local ok, current = pcall(rxp.GetGuideProgress)
        step = ok and tonumber(current) or nil
    end
    return makeRef(guide, nil, routeSettings(rxp)), step
end

--- Parsing sets a few "current guide" fields RestedXP uses for its active guide.
--- Keep them intact while only previewing. It also tells the chat about guides that are missing,
--- which only matters once the player starts one that needs them.
---@param rxp table
---@param action fun(): any
---@return boolean ok
---@return any result
local function withoutSideEffects(rxp, action)
    local name, group = rxp.currentGuideName, rxp.currentGuideGroup
    local step, guide = rxp.step, rxp.guide
    local comms = type(rxp.comms) == "table" and rxp.comms or {}
    local say = comms.PrettyPrint
    comms.PrettyPrint = say and function() end
    local ok, result = pcall(action)
    comms.PrettyPrint = say
    rxp.currentGuideName, rxp.currentGuideGroup = name, group
    rxp.step, rxp.guide = step, guide
    return ok, result
end

---@param rxp table
---@return table<string, string> byTag
---@return table<string, boolean> byName
local function dungeonNames(rxp)
    local byTag, byName = {}, {}
    if type(rxp.GetDungeonName) == "function" then
        for _, tag in ipairs(DUNGEON_TAGS) do
            local ok, name = pcall(rxp.GetDungeonName, tag)
            if ok and type(name) == "string" then
                byTag[tag] = name
                byName[name] = true
            end
        end
    end
    return byTag, byName
end

---@param text any
---@param names table<string, boolean>
---@return string|nil
local function dungeonInEnterText(text, names)
    if type(text) ~= "string" or not text:find("^Enter ") then
        return nil
    end
    for name in pairs(names) do
        if text:find(name, 1, true) then
            return name
        end
    end
    return nil
end

--- A step enters a dungeon if it waits for the dungeon's area or map, carries
--- RestedXP's "EnterXYZ" label or says "Enter <dungeon>" (English guides only).
--- Steps running alongside a later one ("look for a group") mention the same area
--- and must not count; "#completewith next" is simply the way in.
---@param rxp table
---@param step table
---@param names table<string, boolean>
---@return string|nil
local function enteredDungeon(rxp, step, names)
    if step.gfdungeon then
        return step.gfdungeon -- step written by GuideFusion
    end
    if step.completewith and step.completewith ~= "next" then
        return nil
    end
    for _, element in ipairs(step.elements or {}) do
        if element.tag == "subzone" and names[element.map] and (element.flags or 0) % 2 == 0 then
            return element.map
        elseif element.tag == "zone" and type(element.map) == "number" then
            local info = C_Map.GetMapInfo(element.map)
            if info and info.mapType == Enum.UIMapType.Dungeon then
                return info.name
            end
        end
        local named = dungeonInEnterText(element.text, names)
        if named then
            return named
        end
    end
    local tag = type(step.label) == "string" and step.label:match("^Enter(%w+)$")
    if tag and type(rxp.GetDungeonName) == "function" then
        local ok, name = pcall(rxp.GetDungeonName, tag)
        if ok and type(name) == "string" then
            return name
        end
    end
    return nil
end

-- Used if RestedXP does not name a colour itself.
local PLAIN_COLOR = "FFFFFFFF"

--- Guide texts name their colours ("|cRXP_LOOT_"), RestedXP keeps the values.
---@param text string
---@param rxp table
---@return string
local function resolveColors(text, rxp)
    local colors = rxp.guideTextColors or {}
    -- RestedXP notes the number of a person behind the name.
    return (text:gsub("::%d+", ""):gsub("RXP_%u+_", function(name)
        return colors[name] or colors.default and colors.default[name] or PLAIN_COLOR
    end))
end

--- Orders like "Kill X and Y. Loot them for Z": five words besides the names, and an "and" for some of them. What has
--- more to say is not taken for one, whatever the language.
local ORDER_WORDS = 5

--- The names in a sentence that says nothing but whom to kill, and what to loot from them.
---@param text string  with its colours resolved
---@param rxp table
---@return string[]|nil foes  nil if the sentence says more, or something else
---@return string[]|nil loot
local function readOrder(text, rxp)
    local foeColor, lootColor = resolveColors("RXP_ENEMY_", rxp):lower(), resolveColors("RXP_LOOT_", rxp):lower()
    ---@type string[], string[], boolean
    local foes, loot, isOrder = {}, {}, foeColor ~= lootColor
    local rest = text:gsub("|c(%x%x%x%x%x%x%x%x)(.-)|r", function(color, name)
        local list = color:lower() == foeColor and foes or color:lower() == lootColor and loot or nil
        if list then
            list[#list + 1] = strtrim(name)
        else
            isOrder = false
        end
        return " "
    end)
    if not isOrder or #foes == 0 or rest:find("|", 1, true) then
        return nil, nil
    end
    local _, words = rest:gsub("[^ \n.,;:!()]+", "")
    if words > (#loot > 0 and ORDER_WORDS + math.max(0, #foes + #loot - 2) or #foes) then
        return nil, nil
    end
    return foes, loot
end

--- Whom and what a step is about, as far as it says so itself.
---@param step table
---@return GFNamedThing[]
local function thingsOf(step)
    ---@type GFNamedThing[]
    local things = {}
    for _, element in ipairs(step.elements or {}) do
        for _, unit in ipairs(type(element.unitlist) == "table" and element.unitlist or {}) do
            local id = tonumber(unit) or tonumber(tostring(unit):match("::(%d+)$"))
            things[#things + 1] = { kind = "Npc", id = id, name = (tostring(unit):gsub("::%d+$", "")) }
        end
        if element.tag == "collect" and type(element.id) == "number" then
            things[#things + 1] = { kind = "Item", id = element.id }
        elseif element.tag == "complete" and type(element.questId) == "number" then
            for _, id in pairs(ns.QuestData.Get("Quest", element.questId, "requiredSourceItems") or {}) do
                things[#things + 1] = { kind = "Item", id = id }
            end
            for _, objective in ipairs(ns.QuestData.Objectives(element.questId)) do
                if objective.item then
                    things[#things + 1] = { kind = "Item", id = objective.item }
                end
                for _, source in ipairs(objective.sources or {}) do
                    things[#things + 1] = { kind = source[1], id = source[2] }
                end
            end
        end
    end
    return things
end

---@param step table
---@param rxp table
---@return string|nil
local function stepText(step, rxp)
    local lines = {}
    for _, element in ipairs(step.elements or {}) do
        if type(element.text) == "string" and element.text ~= "" and not WAYPOINT_TAGS[element.tag] then
            lines[#lines + 1] = resolveColors(element.text, rxp)
        end
    end
    local text = #lines > 0 and table.concat(lines, "\n") or nil
    if text then
        ns.Names.Note(text, step, thingsOf)
    end
    return text
end

---@param element table
---@return boolean
local function hasPlace(element)
    return WAYPOINT_TAGS[element.tag] and type(element.x) == "number" and type(element.y) == "number"
        and type(element.zone) == "number" or false
end

---@param element table
---@return boolean
local function isRoutePoint(element)
    return hasPlace(element) and element.arrow and not element.lowPrio or false
end

--- Somebody who walks around has only places of second rank. Like RestedXP, the way leads to the first of them then,
--- or else it would go on to the next step.
---@param elements table[]
---@return table|nil
local function spareRoutePoint(elements)
    ---@type table|nil, table|nil
    local second, mark
    for _, element in ipairs(elements) do
        if isRoutePoint(element) then
            return nil
        elseif hasPlace(element) then
            if element.arrow then
                second = second or element
            else
                mark = mark or element
            end
        end
    end
    return second or mark
end

---@param steps table[]
---@param rxp table
---@return GFNode[] nodes
---@return string[] entered  dungeons in order of the first visit
local function readNodes(steps, rxp)
    ---@type GFNode[]
    local nodes = {}
    local _, dungeons = dungeonNames(rxp)
    ---@type GFTravelMode
    local pendingMode = "walk"
    local lastDungeon
    ---@type string[]
    local entered = {}
    ---@type table<string, boolean>
    local isEntered = {}

    for index, step in ipairs(steps) do
        local elements = step.elements or {}
        local travels = false
        for _, element in ipairs(elements) do
            travels = travels or TRAVEL_TAGS[element.tag] ~= nil or element.tag == "zone"
        end

        local dungeon = enteredDungeon(rxp, step, dungeons)
        if dungeon and not isEntered[dungeon] then
            isEntered[dungeon] = true
            entered[#entered + 1] = dungeon
        end

        -- Steps that run alongside others only matter if they move the player.
        if not step.completewith or travels or dungeon then
            local lastNode, title
            ---@type GFNodeKind
            local kind = "path"
            local spare = spareRoutePoint(elements)
            for _, element in ipairs(elements) do
                if element == spare or isRoutePoint(element) then
                    local map, x, y = ns.Geo.ToZone(element.zone, element.x / 100, element.y / 100)
                    lastNode = {
                        map = map, x = x, y = y,
                        wx = element.wx, wy = element.wy, instance = element.instance,
                        mode = pendingMode, kind = "path", step = index, chapter = 1, uid = step.stepId,
                    }
                    nodes[#nodes + 1] = lastNode
                    pendingMode = "walk"
                elseif TRAVEL_TAGS[element.tag] then
                    pendingMode = TRAVEL_TAGS[element.tag]
                end
                local elementKind = KIND_TAGS[element.tag]
                if elementKind and KIND_PRIORITY[elementKind] > KIND_PRIORITY[kind] then
                    kind = elementKind
                    title = type(element.text) == "string" and element.text or nil
                end
            end

            local text = stepText(step, rxp)
            if lastNode then
                lastNode.kind, lastNode.text = kind, text
                lastNode.title = title and resolveColors(title, rxp)
            end

            if dungeon and dungeon ~= lastDungeon then
                local anchor = lastNode or nodes[#nodes]
                if anchor and anchor == lastNode then
                    anchor.kind, anchor.dungeon = "dungeon", dungeon
                elseif anchor then
                    nodes[#nodes + 1] = {
                        map = anchor.map, x = anchor.x, y = anchor.y,
                        wx = anchor.wx, wy = anchor.wy, instance = anchor.instance,
                        mode = "walk", kind = "dungeon", step = index, chapter = 1, uid = step.stepId,
                        dungeon = dungeon, text = text,
                    }
                end
                if anchor then
                    lastDungeon = dungeon
                end
            end
        end
    end
    return nodes, entered
end

---@param rxp table
---@param guide table
---@return string[]
local function skippedDungeons(rxp, guide)
    local byTag = dungeonNames(rxp)
    local seen, skipped = {}, {}
    for _, step in ipairs(guide.steps or {}) do
        local tag = step.dungeon
        if tag and not seen[tag] and byTag[tag] then
            seen[tag] = true
            if not rxp.stepLogic or not rxp.stepLogic.DungeonCheck(step, guide) then
                skipped[#skipped + 1] = byTag[tag]
            end
        end
    end
    return skipped
end

---@param steps table[]
---@return number[]  different quests that are turned in
---@return GFLevelGoal[]
local function questsOf(steps)
    ---@type table<any, boolean>, number[]
    local seen, ids = {}, {}
    ---@type GFLevelGoal[]
    local goals = {}
    for _, step in ipairs(steps) do
        for _, element in ipairs(step.elements or {}) do
            local id = element.tag == "turnin" and element.questId
            if id and not seen[id] then
                seen[id], ids[#ids + 1] = true, id
            elseif element.tag == "xp" and type(element.level) == "number" and not element.textOnly and not element.reverseLogic then
                goals[#goals + 1] = { after = #ids, level = element.level }
            end
        end
    end
    return ids, goals
end

function RestedXP.ReadChapter(ref)
    local rxp = getRXP()
    if not rxp then
        return nil, ref.name
    end
    local ok, result = withoutSideEffects(rxp, function()
        local guide = rxp:FetchGuide(liveGuide(rxp, ref))
        if not guide or not guide.steps then
            return nil
        end
        -- RestedXP's own filter: class, race, settings, includes from other guides.
        local processed = rxp.ProcessGuideTable(guide)
        local nodes, dungeons = readNodes(processed.steps, rxp)
        local questIds, goals = questsOf(processed.steps)
        ---@type GFChapter
        return {
            ref = ref,
            name = ref.name,
            nodes = nodes,
            dungeons = dungeons,
            skippedDungeons = skippedDungeons(rxp, guide),
            steps = #processed.steps, quests = #questIds, questIds = questIds, goals = goals,
        }
    end)
    if not ok or not result then
        return nil, ok and ref.name or tostring(result)
    end
    return result, nil
end

function RestedXP.GetNext(ref)
    local rxp = getRXP()
    local guide = rxp and liveGuide(rxp, ref)
    if not (guide and guide.next and type(rxp.ResolveNextGuide) == "function") then
        return nil
    end
    local ok, following = pcall(rxp.ResolveNextGuide, guide, guide.next)
    return ok and following and makeRef(following, nil, routeSettings(rxp)) or nil
end

--- What the guide itself calls the one after it, even if the player does not have that.
---@param ref GFGuideRef
---@return string|nil
function RestedXP.NextName(ref)
    local rxp = getRXP()
    local guide = rxp and liveGuide(rxp, ref)
    local first = guide and type(guide.next) == "string" and guide.next:match("^%s*([^;]+)")
    local name = first and first:gsub("^.*\\", ""):gsub("^%s+", ""):gsub("%s+$", "")
    return name ~= "" and name or nil
end

-- The guide whose last step is done although RestedXP stayed with it: it knows no guide to go on with, or waits for a
-- task that runs alongside. Then it opens the last step again and says nothing.
---@type table|nil
local overGuide

--- Watches RestedXP go beyond the last step. It does so once the step is done, and when the player asks for the next one.
---@param rxp table
local function watchEnd(rxp)
    hooksecurefunc(rxp, "SetStep", function(first, second)
        local index, guide = type(first) == "table" and second or first, rxp.currentGuide
        local steps = guide and not guide.empty and not guide.loop and guide.steps
        if type(index) ~= "number" or not steps or #steps == 0 then
            return
        elseif index <= #steps then
            if index < #steps or overGuide ~= guide then
                overGuide = nil
            end
        -- If it went on, the guide is another one by now, which is not at its end.
        elseif index == #steps + 1 and rxp.GetGuideProgress() == #steps and overGuide ~= guide then
            overGuide = guide
            C_Timer.After(0, function() ns.Ending.Leave() end)
        end
    end)
end

function RestedXP.IsOver()
    local rxp = getRXP()
    return overGuide ~= nil and rxp ~= nil and rxp.currentGuide == overGuide
end

--- RestedXP remembers the step of every guide, also of those that are closed.
---@param ref GFGuideRef
---@return number
local function savedStep(ref)
    local rxp = getRXP()
    local guide = rxp and liveGuide(rxp, ref)
    if not rxp or not guide or rxp.isOwn or type(rxp.GetGuideProgress) ~= "function" then
        return 1
    end
    local ok, step = pcall(rxp.GetGuideProgress, guide)
    return ok and tonumber(step) or 1
end

function RestedXP.HasEnded(ref, steps)
    return steps ~= nil and steps > 1 and savedStep(ref) >= steps
end

--- One that was left at its last step would be over as soon as it opens.
---@param ref GFGuideRef
function RestedXP.Rewind(ref)
    local rxp = getRXP()
    local guide = rxp and liveGuide(rxp, ref)
    local active = RestedXP.GetActive()
    if not guide or active and active.id == ref.id or type(rxp.SaveGuideProgress) ~= "function" then
        return
    end
    local step = savedStep(ref)
    local chapter = step > 1 and RestedXP.ReadChapter(ref)
    if chapter and RestedXP.HasEnded(ref, chapter.steps) then
        ns.Progress.MarkEnded(ref) -- it stays ticked off, although it begins anew
        rxp.SaveGuideProgress(guide, 1)
    end
end

function RestedXP.Activate(ref)
    local rxp = getRXP()
    local guide = rxp and liveGuide(rxp, ref)
    if not guide then
        return false, ns.L.SOURCE_MISSING
    end
    if InCombatLockdown() then
        return false, ns.L.IN_COMBAT
    end
    rxp:LoadGuide(guide)
    return true, nil
end

function RestedXP.OnGuideChanged(callback)
    ns.Engine.On("guide", callback)
    local aceEvent = LibStub and LibStub("AceEvent-3.0", true)
    if not aceEvent then
        return
    end
    local listener = aceEvent:Embed({})
    listener:RegisterMessage("RXP_GUIDE_LOADED", callback)
end

function RestedXP.OnStepChanged(callback)
    ns.Engine.On("step", callback)
    local aceEvent = LibStub and LibStub("AceEvent-3.0", true)
    if aceEvent then
        aceEvent:Embed({}):RegisterMessage("RXP_STEP_ACTIVATED", callback)
    end
    -- Within a step it goes on to the next place without a message.
    local rxp = getRXP()
    if rxp and type(rxp.UpdateArrowData) == "function" then
        hooksecurefunc(rxp, "UpdateArrowData", function() ns.Trip.Refresh() end)
    end
    if rxp and not rxp.isOwn and type(rxp.SetStep) == "function" then
        watchEnd(rxp)
    end
end

---@param element table
---@return GFNode|table|nil
local function lineSign(element)
    local kind = KIND_TAGS[element.tag] or element.tag == "collect" and "complete" or nil
    return kind and { kind = kind, mode = TRAVEL_TAGS[element.tag] or "walk" } or nil
end

-- RestedXP's icon for "talk to". GuideFusion shows its own sign instead.
local TALK_ICON = "chatbubble"
-- Icons inside a text get the height of its letters, whatever size the guide asks for:
-- otherwise lines with and without icons have different heights.
local INLINE_ICON = "|T%s:12:12:0:0:64:64:5:59:5:59|t"

--- RestedXP takes the text of an objective from the game, which does not always have one.
---@param rxp table
---@param element table
---@return string|nil
local function missingText(rxp, element)
    if element.tag ~= "complete" or type(element.questId) ~= "number" or element.textOnly then
        return nil
    end
    local text = ns.QuestData.ObjectiveTitle(element.questId, element.obj)
    if not text and type(rxp.GetQuestName) == "function" then
        local ok, name = pcall(rxp.GetQuestName, element.questId)
        text = ok and type(name) == "string" and ns.L.OWN_COMPLETE:format(name) or nil
    end
    return text
end

--- The place a step leads to, as a task of its own.
---@param step table
---@return string|nil
local function travelText(step)
    for _, element in ipairs(step.elements or {}) do
        if isRoutePoint(element) then
            local zone = ns.Geo.MapName((ns.Geo.ToZone(element.zone, element.x / 100, element.y / 100)))
            return zone and ns.L.STEP_TRAVEL:format(zone)
        end
    end
    return nil
end

--- State of an objective straight from the quest log. RestedXP reads it once while the game is
--- still loading, and then not again before the next change in the log.
---@param rxp table
---@param element table
---@return string|nil  "Name: 0/1", the name may be missing for a moment
local function loggedText(rxp, element)
    if element.tag ~= "complete" or element.rawtext or type(element.questId) ~= "number"
        or type(rxp.IsOnQuest) ~= "function" or not (C_QuestLog and C_QuestLog.GetQuestObjectives) then
        return nil
    end
    local ok, isOnQuest = pcall(rxp.IsOnQuest, element.questId)
    if not (ok and isOnQuest) then
        return nil
    end
    local isRead, objectives = pcall(C_QuestLog.GetQuestObjectives, element.questId)
    local objective = isRead and type(objectives) == "table" and objectives[element.obj]
    if type(objective) ~= "table" then
        return nil
    end
    local text = ns.Plain(objective.text)
    text = type(text) == "string" and strtrim(text) or ""
    local done, wanted = ns.Plain(objective.numFulfilled), ns.Plain(objective.numRequired)
    if not text:find("%d+/%d+") and type(done) == "number" and type(wanted) == "number" and wanted > 0 then
        text = ("%s: %d/%d"):format(text, done, wanted)
    end
    return text ~= "" and text or nil
end

--- Text of a line without the icon in front that only tells its kind.
---@param rxp table
---@param element table
---@return string|nil  nil if there is none, or none yet
---@return string|nil icon  Media name of the own sign for it
local function gameText(rxp, element)
    local missing = element.tag == "fly" and RestedXP.MissingFlight(element)
    if missing then
        return ns.L.WALK_INSTEAD:format(missing.name), "waypoint"
    end
    local text = element.text
    -- While RestedXP waits for the game it only says so.
    local isWaiting = element.tag == "complete" and element.requestFromServer and tostring(text):find("%.%.%.$")
    if type(text) ~= "string" or strtrim(text) == "" or isWaiting
        or element.tag == "complete" and not text:find("%d+/%d+") then
        text = loggedText(rxp, element) or not isWaiting and text or nil
    end
    if type(text) ~= "string" or strtrim(text) == "" then
        return nil
    end
    if type(rxp.ReplaceNpcIds) == "function" then
        local ok, named = pcall(rxp.ReplaceNpcIds, text, element)
        text = ok and type(named) == "string" and named or text
    end
    text = strtrim(resolveColors(text, rxp))
    if element.step then
        ns.Names.Note(text, element.step, thingsOf)
    end
    text = ns.Names.Translate(text)
    local icon
    local lead, rest = text:match("^|T([^|:]+)[^|]*|t%s*(.+)$")
    if lead and lead:lower():find("^interface/") then
        icon, text = lead:lower():find(TALK_ICON, 1, true) and "talk" or nil, rest
    end
    return (text:gsub("|T([^|:]+):%d+|t", function(file) return INLINE_ICON:format(file) end)), icon
end

--- The same, with a text of our own where the game has none.
---@param rxp table
---@param element table
---@return string|nil
---@return string|nil icon
local function lineText(rxp, element)
    local text, icon = gameText(rxp, element)
    return text or missingText(rxp, element), icon
end

--- The order for an objective with its count: "Kill X and loot: Y  3/8".
---@param element table
---@param text string|nil  what RestedXP says, nil if the game tells nothing
---@return string|nil  nil if it cannot be told which objective is meant
local function orderWithCount(element, text)
    local orders = ns.QuestData.Orders(element.questId)
    if not text then
        return orders[element.obj] and orders[element.obj].text
    end
    -- The game may count the objectives in another order, so the name decides. The longest one
    -- wins, because one name can be part of another.
    ---@type { name: string, text: string|nil }|nil
    local best
    for _, order in ipairs(orders) do
        if order.name and text:find(order.name, 1, true) and (not best or #order.name > #best.name) then
            best = order
        end
    end
    local count = text:match("%d+/%d+")
    -- The name of an item may still be on its way, with a single objective it is clear anyway.
    best = best or #orders == 1 and text:find("^%s*:?%s*%d+/%d+%s*$") and orders[1] or nil
    return best and best.text and best.text .. (count and "  " .. count or "")
end

---@class GFElementText
---@field element table
---@field text string
---@field icon string|nil

--- What a step says. Our own order and the objectives below it are one and the same task, so
--- they share a line wherever it is clear what belongs together.
---@param rxp table
---@param step table
---@return GFElementText[]
local function textsOf(rxp, step)
    ---@type GFElementText[], table<table, string>
    local texts, merged = {}, {}
    local hasOrder, isClear = false, true
    for _, element in ipairs(step.elements or {}) do
        hasOrder = hasOrder or element.isOrder == true
        if element.tag == "complete" and type(element.questId) == "number" then
            merged[element] = orderWithCount(element, gameText(rxp, element))
            isClear = isClear and merged[element] ~= nil
        end
    end
    local isMerged = hasOrder and isClear and next(merged) ~= nil
    for _, element in ipairs(step.elements or {}) do
        local text, icon = lineText(rxp, element)
        if isMerged then
            text = not element.isOrder and (merged[element] or text) or nil
        end
        if text then
            texts[#texts + 1] = { element = element, text = text, icon = icon }
        end
    end
    return texts
end

--- Advice of the guide's author begins in the warning colour, or with a name and goes on in it. Lines to tick off can
--- do so as well, but those are tasks.
---@param element table
---@return boolean
local function isHint(element)
    if not element.textOnly or lineSign(element) then
        return false
    end
    local text = element.text
    return text:find("^%s*|cRXP_WARN_") ~= nil
        or text:find("|cRXP_WARN_", 1, true) ~= nil and strtrim((text:gsub("|c.-|r", ""))) == ""
end

--- Guides may name things in the plural, so the last letters do not count.
---@param name string
---@param tasks string
---@return boolean
local function isNamed(name, tasks)
    return tasks:find(#name >= 8 and name:sub(1, -4) or name, 1, true) ~= nil
end

--- Whom to kill, if a sentence says nothing else that is not in the tasks below it.
---@param text string
---@param rxp table
---@param tasks string  all tasks of the step
---@return string|nil
local function foesOf(text, rxp, tasks)
    local foes, loot = readOrder(text, rxp)
    if not foes or not loot or tasks == "" then
        return nil
    end
    for _, name in ipairs(loot) do
        if not isNamed(name, tasks) then
            return nil
        end
    end
    ---@type string[]
    local others = {}
    for _, name in ipairs(foes) do
        if not isNamed(name, tasks) then
            others[#others + 1] = "|c" .. resolveColors("RXP_ENEMY_", rxp) .. name .. "|r"
        end
    end
    -- Without loot it must be them the tasks are about.
    if #loot == 0 and #others == #foes then
        return nil
    end
    return table.concat(others, ", ")
end

--- Ticks a line the way a click on RestedXP's own box does.
---@param rxp table
---@param element table
---@param isDone boolean
local function tick(rxp, element, isDone)
    local box = element.frame and element.frame.button
    if box and box.SetChecked then
        box:SetChecked(isDone)
    end
    rxp.ActiveStepElementPostClick({
        GetParent = function() return { element = element } end,
        GetChecked = function() return isDone end,
    })
end

-- RestedXP's mark for objectives that only count for somebody who has the quest anyway.
local ONLY_WITH_QUEST = 2

--- Whether a step only mentions an objective: RestedXP ticks it off by itself, because the character does not have the
--- quest and the guide does not ask for it. Its count would look like something that is still to be done.
---@param rxp table
---@param element table
---@return boolean
local function isOnlyMentioned(rxp, element)
    if element.tag ~= "complete" or type(element.questId) ~= "number" or not (element.completed or element.skip)
        or type(rxp.IsOnQuest) ~= "function" then
        return false
    end
    local flags = tonumber(element.flags) or 0
    if not element.textOnly and math.floor(flags / ONLY_WITH_QUEST) % 2 == 0 then
        return false
    end
    local ok, isOnQuest = pcall(rxp.IsOnQuest, element.questId)
    return ok and not isOnQuest
end

--- "Optional: Threat of the Winterfall, from Donova Snowden"
---@param id number
---@return GFStepLine|nil  nil if the character cannot accept the quest
local function optionalLine(id)
    local giver = ns.QuestData.IsMissing(id) and ns.QuestData.Start(id)
    if not giver then
        return nil
    end
    return { text = ns.L.QUEST_OPTIONAL:format(ns.QuestData.Name(id), giver.name), isHint = true, isDone = false }
end

---@param rxp table
---@param step table
---@return GFStepLine[]
local function readLines(rxp, step)
    ---@type GFStepLine[]
    local lines = {}
    local canTick = type(rxp.ActiveStepElementPostClick) == "function"
    ---@type table<number, boolean>, GFStepLine[]
    local isMentioned, optional = {}, {}
    for _, each in ipairs(textsOf(rxp, step)) do
        local element = each.element
        local isInfo = element.textOnly or element.optional or not canTick
        local isLeftOut = isOnlyMentioned(rxp, element)
        if isLeftOut and not isMentioned[element.questId] then
            isMentioned[element.questId] = true
            optional[#optional + 1] = optionalLine(element.questId)
        end
        lines[#lines + 1] = not isLeftOut and {
            isInfo = element.textOnly and true or nil,
            text = each.text, sign = lineSign(element), icon = each.icon, isHint = isHint(element),
            quest = element.tag == "complete" and ns.QuestData.Name(element.questId) or nil,
            questId = element.tag == "complete" and type(element.questId) == "number" and element.questId or nil,
            isDone = not element.textOnly and (element.completed or element.skip) and true or false,
            -- What the game reports as done cannot be reopened.
            Toggle = not isInfo and function(isDone)
                if not element.completed then
                    tick(rxp, element, isDone)
                end
            end or nil,
        } or nil
    end
    for _, line in ipairs(optional) do
        lines[#lines + 1] = line
    end
    ---@type string[]
    local tasks = {}
    for _, line in ipairs(lines) do
        tasks[#tasks + 1] = line.Toggle and ns.Theme.WithoutColors(line.text) or nil
    end
    local all = table.concat(tasks, "\n")
    for _, line in ipairs(lines) do
        if not line.Toggle and not line.isHint and not line.sign then
            line.foes = foesOf(line.text, rxp, all)
        end
    end
    return lines
end

---@type table<string, GFPlace|false>
local objectivePlaces = {}

--- Where the objective is that a line is about, as QuestieDB knows it.
---@param id number
---@param text string
---@return GFPlace|nil
local function objectivePlace(id, text)
    local index = ns.QuestData.ObjectiveIn(id, text)
    if not index then
        return nil
    end
    local key = id .. ":" .. index
    if objectivePlaces[key] == nil then
        local objective = ns.QuestData.Objectives(id)[index]
        objectivePlaces[key] = objective and objective.place and objective.place.map and objective.place or false
    end
    return objectivePlaces[key] or nil
end

-- Closer than this the character is at a place, even if the guide asks for less.
local REACH_YARDS = 12
-- Nobody needs the hearthstone for a place this close.
local NO_HEARTH_YARDS = 600
-- Who stands at the flight master the step flies to has arrived.
local REACH_FLIGHT_YARDS = 60

--- Which places of the current step the character has been at. RestedXP may want somebody to come closer than the arrow
--- does before it says "You are there", and for some places its own arrow has to point there. Kept over a reload, or the way would lead back to the first one.
---@param rxp table
---@param index number
---@return table<number, boolean>  by the place among the elements of the step
local function passedPlaces(rxp, index)
    local guide = rxp.currentGuide
    local key = tostring(guide.key or guide.name)
    local store = GuideFusionRoutes.passed
    if not store or store.guide ~= key or store.step ~= index then
        store = { guide = key, step = index, places = {} }
        GuideFusionRoutes.passed = store
    end
    return store.places
end

---@param step table
---@param element table
---@return number|nil
local function placeNumber(step, element)
    for i, each in ipairs(step.elements or {}) do
        if each == element then
            return i
        end
    end
    return nil
end

-- A place on the way is left out where it would be a detour: this many times as long as going straight on. It comes back
-- once it lies on the way again, for example because the character walks around a hill.
local DETOUR_FROM, DETOUR_UNTIL = 1.5, 1.2
-- Shorter legs are bends in caves and houses, and more places than this are a round to walk and not a way to somewhere.
local MIN_LEG_YARDS, MAX_WAY_PLACES = 60, 3
---@type table<table, boolean>
local leftOut = setmetatable({}, { __mode = "k" })

--- Whether the second place belongs to what is to be done at the first one.
---@param here table
---@param following table
---@return boolean
local function isSameTask(here, following)
    return (following.parent == here.parent or type(here.parent) ~= "table") and (here.lowPrio or not following.lowPrio) and true or false
end

--- Whether the character would have to turn back for a place that only leads to the following one.
---@param here table
---@param following table
---@return boolean
local function isDetour(here, following)
    local player = not (IsIndoors and ns.Plain(IsIndoors())) and ns.Trip.PlayerPoint()
    local Distance = ns.Journey.Distance
    local leg = Distance(here, following)
    local first, straight = player and Distance(player, here), player and Distance(player, following)
    local isOut = leg and first and straight and leg >= MIN_LEG_YARDS
        and first + leg > straight * (leftOut[here] and DETOUR_UNTIL or DETOUR_FROM) or false
    leftOut[here] = isOut or nil
    return isOut
end

-- A place of the guide this close to where an enemy or an object stands is the one to go to.
local SAME_SPOT_YARDS = 60

---@type table<table, GFNode|false>  by element; asked for several times a second
local spots = setmetatable({}, { __mode = "k" })

--- Where the one is that a line asks for, if there is only one.
---@param rxp table
---@param element table
---@return GFNode|nil
local function onlySpot(rxp, element)
    if element.tag ~= "complete" or type(element.questId) ~= "number" then
        return nil
    end
    if spots[element] == nil then
        local text = gameText(rxp, element)
        if not (text and text:find("%d+/%d+")) then
            return nil -- RestedXP still waits for the game
        end
        local place = objectivePlace(element.questId, text)
        spots[element] = place and place.isOnly and ns.Geo.NewTarget(place.map, place.x / 100, place.y / 100) or false
    end
    return spots[element] or nil
end

--- Which place of a step is the goal itself. QuestieDB knows it if what is asked for is only found at one spot; the
--- other places then are the way there, or a round for somebody who walks about.
---@param rxp table
---@param step table
---@return table|nil
local function goalPlace(rxp, step)
    if not ns.QuestData.IsAvailable() then
        return nil
    end
    ---@type table|nil, table|nil
    local last, done
    for _, element in ipairs(step.elements or {}) do
        last = isRoutePoint(element) and element.wx and element or last
    end
    for _, element in ipairs(step.elements or {}) do
        local spot = onlySpot(rxp, element)
        ---@type table|nil, number
        local best, nearest = nil, SAME_SPOT_YARDS
        for _, each in ipairs(spot and step.elements or {}) do
            local yards = isRoutePoint(each) and ns.Journey.Distance(each, spot)
            if yards and yards <= nearest then
                best, nearest = each, yards
            end
        end
        if best and not (element.completed or element.skip) then
            return best
        end
        done = best or done
    end
    return done == last and done or nil -- what is left to do there, such as taking what was dropped
end

---@class GFHunt
---@field element table        the line that asks for the enemies or things
---@field spots GFSpot[]       where they are
---@field near table<table, boolean>  which places of the step lie among them

---@type table<table, GFHunt|false>  by element
local hunts = setmetatable({}, { __mode = "k" })
-- QuestieDB and the game may not know everything right after the start. What was not found is looked for again.
local ASK_AGAIN_SECONDS = 10
---@type table<table, number>
local askedAt = setmetatable({}, { __mode = "k" })

--- Guides ask for things of a quest as its objective or as items to collect.
---@param rxp table
---@param element table
---@return GFSpot[]|nil  nil if it cannot be told yet
local function spotsFor(rxp, element)
    if element.tag == "collect" then
        return ns.QuestData.ItemSpots(element.id)
    end
    local text = gameText(rxp, element)
    if not (text and text:find("%d+/%d+")) then
        return nil -- RestedXP still waits for the game
    end
    local index = ns.QuestData.ObjectiveIn(element.questId, text)
    local objective = index and ns.QuestData.Objectives(element.questId)[index]
    return objective and ns.QuestData.Spots(objective) or nil
end

--- What a line asks for, if it is found at several spots that are known.
---@param rxp table
---@param element table
---@return GFHunt|nil
local function huntOf(rxp, element)
    local isAsked = element.tag == "complete" and type(element.questId) == "number"
        or element.tag == "collect" and type(element.id) == "number"
    if not isAsked or element.completed or element.skip then
        return nil
    end
    if not hunts[element] and GetTime() - (askedAt[element] or -math.huge) >= ASK_AGAIN_SECONDS then
        askedAt[element] = GetTime()
        local found = spotsFor(rxp, element) or {}
        hunts[element] = #found > 1 and { element = element, spots = found, near = setmetatable({}, { __mode = "k" }) } or false
    end
    return hunts[element] or nil
end

---@param hunt GFHunt
---@param place GFPathPoint|table
---@return number yards  to the closest spot
local function yardsToSpots(hunt, place)
    local nearest = math.huge
    for _, spot in ipairs(hunt.spots) do
        nearest = math.min(nearest, ns.Journey.Distance(place, spot) or math.huge)
    end
    return nearest
end

--- Whether a place of the step is there for the hunt: it lies among the spots and belongs to no other task.
---@param hunt GFHunt
---@param place table
---@return boolean
local function isHuntPlace(hunt, place)
    local parent = type(place.parent) == "table" and place.parent or nil
    if parent and parent ~= hunt.element and KIND_TAGS[parent.tag] then
        return false
    end
    if hunt.near[place] == nil then
        hunt.near[place] = yardsToSpots(hunt, place) <= SAME_SPOT_YARDS
    end
    return hunt.near[place]
end

-- Another place of the hunt has to be this many yards closer before the way changes over to it.
local CLOSER = 40
---@type table|nil
local huntPlace

-- The character has been at a spot if it came this close, and the enemies there are back after some minutes.
local SEEN_YARDS, SEEN_SECONDS = 20, 180
-- Farther than any way.
local SEEN_EFFORT = 1e6
-- Farther away than this the guide leads to the hunt, as long as it has a place to lead to.
local HUNT_YARDS = 300

--- The closest spot of a hunt where the character has not just been.
---@param hunt GFHunt
---@param player GFPathPoint
---@param limit number  yards
---@return GFSpot|nil
---@return number|nil yards  the longer, the less it is worth going there
local function nextSpot(hunt, player, limit)
    local now = GetTime()
    ---@type GFSpot|nil, number, GFSpot|nil
    local best, nearest, oldest = nil, limit, nil
    for _, spot in ipairs(hunt.spots) do
        local yards = ns.Journey.Distance(player, spot)
        if yards and yards <= SEEN_YARDS then
            spot.seen = now
        elseif yards and yards <= limit then
            yards = yards - (spot == huntPlace and CLOSER or 0)
            if not (spot.seen and now - spot.seen < SEEN_SECONDS) then
                if not best or yards < nearest then
                    best, nearest = spot, yards
                end
            elseif not oldest or spot.seen < oldest.seen then
                oldest = spot
            end
        end
    end
    if best then
        return best, nearest
    end
    return oldest, oldest and SEEN_EFFORT + oldest.seen or nil -- only if nothing else is left anywhere
end

--- The first place on the way to a hunt that the character still needs.
---@param way table[]
---@param goal table
---@param player GFPathPoint
---@return table|nil
local function placeBefore(way, goal, player)
    local straight = ns.Journey.Distance(player, goal)
    for i, element in ipairs(way) do
        local leg = ns.Journey.Distance(element, goal)
        -- The last one may be the way in, such as a gate. It is only left out if it is a real detour.
        local isBack = i < #way and leg and straight and leg > straight
        if not element.dynamic and not isBack and not isDetour(element, goal) then
            return element
        end
    end
    return nil
end

--- Where to go for enemies or things with several spots: the closest place of the guide that lies among them. If none is
--- left, from spot to spot. Places elsewhere only count while the character is not there yet, and only if they bring it
--- closer. They may be on the way, or the guide goes on to another area while there is still something to do here.
---@param rxp table
---@param step table
---@param open table[]  places that are not reached yet, in order
---@return table|nil
local function placeOfHunt(rxp, step, open)
    local player = ns.QuestData.IsAvailable() and ns.Trip.PlayerPoint()
    if not player then
        return nil
    end
    local isIndoors = IsIndoors and ns.Plain(IsIndoors())
    local Distance = ns.Journey.Distance
    ---@type GFSpot|nil, number, boolean
    local spot, effort, isAmongAny = nil, math.huge, false
    for _, line in ipairs(step.elements or {}) do
        local hunt = huntOf(rxp, line)
        ---@type table|nil, number
        local best, nearest = nil, math.huge
        ---@type table[]
        local way = {}
        for _, element in ipairs(hunt and open or {}) do
            if not isHuntPlace(hunt --[[@as GFHunt]], element) then
                way[#way + 1] = not best and element or nil
            elseif not (element.generated and element.lowPrio) then
                local yards = (Distance(player, element) or math.huge) - (element == huntPlace and CLOSER or 0)
                if not best or yards < nearest then
                    best, nearest = element, yards
                end
            end
        end
        local isThere = hunt and yardsToSpots(hunt, player) <= SAME_SPOT_YARDS
        if hunt and isIndoors and (best or not isThere) then
            return nil -- in caves the order of the guide is the way
        end
        if best then
            huntPlace = best
            return not isThere and placeBefore(way, best, player) or best
        end
        -- Of several kinds of enemies the closest one is next.
        local found, yards = nil, nil
        if hunt then
            found, yards = nextSpot(hunt, player, #open > 0 and HUNT_YARDS or math.huge)
        end
        isAmongAny = isAmongAny or isThere or false
        if found and yards < effort then
            spot, effort = found, yards
        end
    end
    if spot then
        huntPlace = spot
        return not isAmongAny and placeBefore(open, spot, player) or spot
    end
    return nil
end

--- The place of a step that is next: not reached yet, and for a task that is still open. Steps that run alongside have
--- places as well, they do not count.
---@param rxp table
---@param step table
---@param index number
---@return table|nil
---@return boolean|nil isGoal  nothing of the step lies behind it
local function livePlace(rxp, step, index)
    local passed, target = passedPlaces(rxp, index), goalPlace(rxp, step)
    ---@type table[]
    local places = {}
    for _, element in ipairs(rxp.activeWaypoints or {}) do
        if element.step == step then
            places[#places + 1] = element
        end
    end
    ---@type table[], table[]
    local open, second = {}, {}
    for _, element in ipairs(#places > 0 and places or step.elements or {}) do
        local parent = type(element.parent) == "table" and element.parent or nil
        if (element.generated or hasPlace(element) and element.arrow) and element.wx and not element.hidden
            and not element.skip and not (parent and (parent.completed or parent.skip))
            and not (element.text and element.completed) and element ~= target
            and not passed[placeNumber(step, element) or 0] then
            local list = element.lowPrio and second or open
            list[#list + 1] = element
        end
    end
    for _, element in ipairs(second) do
        open[#open + 1] = element
    end
    if target then
        for _, element in ipairs(open) do
            if placeNumber(step, element) and placeNumber(step, element) < placeNumber(step, target)
                and not element.dynamic and not isDetour(element, target) then
                return element
            end
        end
        return target, true
    end
    local hunting = placeOfHunt(rxp, step, open)
    if hunting then
        return hunting
    end
    local at = 1
    while #open <= MAX_WAY_PLACES and open[at + 1] and not open[at].dynamic and isSameTask(open[at], open[at + 1])
        and isDetour(open[at], open[at + 1]) do
        at = at + 1
    end
    if open[at] then
        return open[at]
    end
    -- All were reached: what is to be done is at the last one.
    ---@type table|nil, boolean
    local last, isReached = nil, false
    for i, element in ipairs(step.elements or {}) do
        if isRoutePoint(element) and element.wx then
            last, isReached = element, isReached or element.skip == true or passed[i] == true
        end
    end
    return isReached and last or nil
end

--- The character is at the place the way leads to. Goes on to the next one of the same task, if there is one.
---@return boolean hasNext
function RestedXP.PassPlace()
    local rxp = getRXP()
    local _, index = RestedXP.GetActive()
    local step = rxp and index and rxp.currentGuide.steps and rxp.currentGuide.steps[index]
    ---@type table|nil
    local flight
    if step then
        flight = select(2, RestedXP.OpenFlight(step))
    end
    if flight then
        tick(rxp, flight, true) -- it is there already, with a flight of its own or on foot
        return true
    end
    local here, isGoal
    if step then
        here, isGoal = livePlace(rxp, step, index)
    end
    local number = here and not isGoal and not here.dynamic and placeNumber(step, here)
    if not number then
        return false
    end
    local passed = passedPlaces(rxp, index)
    if passed[number] then
        return false
    end
    passed[number] = true
    local following = livePlace(rxp, step, index)
    local leadsOn = goalPlace(rxp, step) ~= nil or following ~= nil and following == huntPlace
    if following and following ~= here and (leadsOn or isSameTask(here, following)) then
        return true
    end
    passed[number] = nil
    return false
end

--- How to get to a place of the step: by what was asked for right before it, as long as that is still to be done.
---@param rxp table
---@param step table
---@param index number
---@param place table
---@return GFTravelMode
local function wayTo(rxp, step, index, place)
    ---@type GFTravelMode
    local mode = "walk"
    for i = 1, index do
        local each = rxp.currentGuide.steps[i]
        if each == step or each.active and not each.completed then
            for _, element in ipairs(each.elements or {}) do
                if element == place then
                    local player = mode == "hearth" and ns.Trip.PlayerPoint()
                    local yards = player and ns.Journey.Distance(player, place)
                    return yards and yards <= NO_HEARTH_YARDS and "walk" or mode
                elseif isRoutePoint(element) then
                    mode = "walk"
                elseif TRAVEL_TAGS[element.tag] and not (element.completed or element.skip) then
                    mode = TRAVEL_TAGS[element.tag]
                end
            end
        end
    end
    return "walk"
end

--- Where to go for the current step. Without any place in the guide QuestieDB may know one, the next step is not meant.
---@return GFNode|nil
function RestedXP.GetAim()
    local rxp = getRXP()
    local _, index = RestedXP.GetActive()
    local step = rxp and index and rxp.currentGuide.steps and rxp.currentGuide.steps[index]
    if not step or ns.Wait.Step() then
        return nil
    end
    local flight = RestedXP.OpenFlight(step)
    if flight then
        return {
            wx = flight.wx, wy = flight.wy, instance = flight.instance, mode = "fly", kind = "travel", step = index, chapter = 1,
            title = ns.L.TAKE_FLIGHT:format(flight.name), text = stepText(step, rxp), reach = REACH_FLIGHT_YARDS,
        }
    end
    local live = livePlace(rxp, step, index)
    if live then
        local map, x, y = ns.Geo.ToZone(live.zone, live.x / 100, live.y / 100)
        return {
            map = map, x = x, y = y, wx = live.wx, wy = live.wy, instance = live.instance,
            mode = wayTo(rxp, step, index, live), kind = live == huntPlace and "complete" or "path", step = index, chapter = 1, isOnRoute = true, text = stepText(step, rxp),
            reach = math.max(REACH_YARDS, math.abs(tonumber(live.radius) or 0)),
        }
    end
    if not ns.QuestData.IsAvailable() then
        return nil
    end
    for _, element in ipairs(step.elements or {}) do
        if hasPlace(element) or TRAVEL_TAGS[element.tag] then
            return nil
        end
    end
    for _, element in ipairs(step.elements or {}) do
        if element.tag == "complete" and type(element.questId) == "number" and not (element.completed or element.skip) then
            local text = gameText(rxp, element)
            local place = text and objectivePlace(element.questId, text)
            if place then
                local node = ns.Geo.NewTarget(place.map, place.x / 100, place.y / 100, text --[[@as string]], text)
                node.kind, node.step, node.chapter = "complete", index, 1
                return node
            end
        end
    end
    return nil
end

--- Where the running guide deals with a quest, and what the game knows about it. For the search for errors.
---@param rxp table
---@param id number
---@return string
local function explainQuest(rxp, id)
    local log = C_QuestLog or {}
    local found = {
        ("quest %d: in log %s, turned in %s, missing %s"):format(id, tostring(log.IsOnQuest and ns.Plain(log.IsOnQuest(id))),
            tostring(log.IsQuestFlaggedCompleted and ns.Plain(log.IsQuestFlaggedCompleted(id))), tostring(ns.QuestData.IsMissing(id))),
    }
    for i, step in ipairs(rxp.currentGuide.steps) do
        for _, element in ipairs(step.elements or {}) do
            if element.questId == id and element.tag ~= "complete" then
                found[#found + 1] = ("%s in step %d%s%s"):format(tostring(element.tag), i, element.completed and " completed" or "",
                    element.skip and " skip" or "")
            end
        end
    end
    for _, entry in ipairs(type(rxp.pickUpList) == "table" and rxp.pickUpList[id] or {}) do
        found[#found + 1] = #found < 8 and "accepted in " .. tostring(entry.name) or nil
    end
    return table.concat(found, "; ")
end

---@return string[]
function RestedXP.ExplainAim()
    local rxp = getRXP()
    local _, index = RestedXP.GetActive()
    local step = rxp and index and rxp.currentGuide.steps and rxp.currentGuide.steps[index]
    ---@type string[]
    local lines = {}
    local flight = step and RestedXP.OpenFlight(step)
    lines[1] = flight and ("flies to %s (%d)"):format(flight.name, flight.flight) or nil
    local passed, target = step and passedPlaces(rxp, index) or {}, step and goalPlace(rxp, step)
    ---@type GFHunt|nil
    local hunt
    for _, element in ipairs(step and ns.QuestData.IsAvailable() and step.elements or {}) do
        hunt = hunt or huntOf(rxp, element)
    end
    local player = ns.Trip.PlayerPoint()
    if hunt and player then
        lines[#lines + 1] = ("QuestieDB: %d spots, the closest %.0f yards away%s"):format(#hunt.spots, yardsToSpots(hunt, player),
            huntPlace and huntPlace == livePlace(rxp, step, index) and not placeNumber(step, huntPlace) and ", leads from spot to spot" or "")
    end
    lines[#lines + 1] = ("indoors: %s, QuestieDB: %s, picked by: %s"):format(tostring(IsIndoors and ns.Plain(IsIndoors())),
        tostring(ns.QuestData.IsAvailable()), huntPlace and "hunt" or "guide")
    for _, element in ipairs(step and step.elements or {}) do
        if (element.tag == "complete" or element.tag == "collect") and #lines < 6 then
            local found = spotsFor(rxp, element)
            lines[#lines + 1] = ("%s %s: %s spots%s%s"):format(element.tag, tostring(element.questId or element.id),
                found and tostring(#found) or "unknown", element.completed and ", completed" or "", element.skip and ", skip" or "")
        end
    end
    ---@type table<number, boolean>
    local isTold = {}
    for _, element in ipairs(step and step.elements or {}) do
        local id = element.questId
        if type(id) == "number" and not isTold[id] and #lines < 10 then
            isTold[id] = true
            lines[#lines + 1] = explainQuest(rxp, id)
        end
    end
    for i, element in ipairs(step and step.elements or {}) do
        if type(element.x) == "number" and type(element.y) == "number" and #lines < 20 then
            local flags = {}
            for _, key in ipairs({ "arrow", "lowPrio", "skip", "hidden", "completed", "dynamic" }) do
                flags[#flags + 1] = element[key] and key or nil
            end
            flags[#flags + 1] = passed[i] and "reached" or nil
            flags[#flags + 1] = element == target and "goal" or nil
            flags[#flags + 1] = leftOut[element] and "detour" or nil
            flags[#flags + 1] = hunt and element.wx and isHuntPlace(hunt, element) and "among them" or nil
            lines[#lines + 1] = ("%s %.1f %.1f: %s"):format(tostring(element.tag), element.x, element.y, table.concat(flags, " "))
        end
    end
    return lines
end

---@param a GFNode|nil
---@param b GFNode|nil
---@return boolean
function RestedXP.IsSameAim(a, b)
    if not (a and b) then
        return a == b
    end
    return a.step == b.step and a.map == b.map and a.x == b.x and a.y == b.y and a.title == b.title and a.mode == b.mode
end

--- First steps after the current one that ask for something.
---@param rxp table
---@param steps table[]
---@param current number
---@param count number
---@return string[]
local function readFollowing(rxp, steps, current, count)
    ---@type string[]
    local texts = {}
    for index = current + 1, #steps do
        if #texts >= count then
            break
        end
        local step = steps[index]
        if not (step.active or step.completewith or step.sticky or step.completed or step.hidewindow) then
            local best, rank = nil, -1
            for _, each in ipairs(textsOf(rxp, step)) do
                local priority = KIND_PRIORITY[KIND_TAGS[each.element.tag] or "path"]
                if priority > rank then
                    best, rank = each.text, priority
                end
            end
            texts[#texts + 1] = best and best:gsub("|T.-|t", ""):gsub("%s*\n%s*", "  ") or nil
        end
    end
    return texts
end

--- RestedXP stops working on steps while it is switched off or its window is hidden with
--- its own option.
---@param rxp table
local function wake(rxp)
    local profile = rxp.settings and rxp.settings.profile
    if not profile then
        return
    end
    if profile.hideGuideWindow then
        profile.hideGuideWindow = false
        rxp.RXPFrame:SetShown(profile.showEnabled ~= false)
    end
    if profile.showEnabled == false and type(rxp.settings.ToggleActive) == "function" then
        rxp.settings.ToggleActive()
    end
end

function RestedXP.GetState(ahead)
    local rxp = getRXP()
    local guide = rxp and rxp.currentGuide
    local active = rxp and type(rxp.RXPFrame) == "table" and rxp.RXPFrame.activeSteps
    if not guide or guide.empty or type(guide.steps) ~= "table" or type(active) ~= "table" then
        return nil
    end
    local _, current = RestedXP.GetActive()
    current = current or 1
    ---@type GFActiveStep[]
    local steps = {}
    ---@type number|nil
    local map
    for _, element in ipairs(guide.steps[current] and guide.steps[current].elements or {}) do
        if type(element.zone) == "number" and type(element.x) == "number" and type(element.y) == "number" then
            map = ns.Geo.ToZone(element.zone, element.x / 100, element.y / 100)
        end
    end
    for _, step in ipairs(active) do
        if step.active and not step.hidewindow and not step.hidetip then
            local lines = readLines(rxp, step)
            local isMain = step.index == current
            if isMain and #lines == 0 then
                lines[1] = { text = travelText(step) or ns.L.STEP_SILENT, icon = "waypoint", isDone = false }
            end
            if #lines > 0 then
                table.insert(steps, isMain and 1 or #steps + 1, { index = step.index, isMain = isMain, lines = lines })
            end
        end
    end
    local ref = RestedXP.IsOver() and RestedXP.GetActive()
    if ref and not ns.Routes.Of(ref) then
        steps = { { index = current, isMain = true, lines = { { text = ns.L.GUIDE_OVER, icon = "done", isDone = false } } } }
    end
    return {
        name = guide.displayname or guide.name, step = current, total = #guide.steps, steps = steps, map = map,
        following = readFollowing(rxp, guide.steps, current, ahead),
        problem = rxp.isHidden and ns.L.SOURCE_ASLEEP or nil,
        Repair = function() wake(rxp) end,
    }
end

---@type table|nil, number|nil, number[]
local listedSteps, listedLevel, listed = nil, nil, {}

--- The same steps as in RestedXP's own list.
function RestedXP.GetStepList()
    local rxp = getRXP()
    local steps = rxp and rxp.currentGuide and rxp.currentGuide.steps
    local level = UnitLevel("player")
    if steps ~= listedSteps or level ~= listedLevel then
        listedSteps, listedLevel, listed = steps, level, {}
        for index, step in ipairs(steps or {}) do
            if not (step.hidewindow or step.hidetip or step.optional or (tonumber(step.level) or 0) > level) then
                listed[#listed + 1] = index
            end
        end
    end
    return listed
end

function RestedXP.GetStepLines(index)
    local rxp, Theme = getRXP(), ns.Theme
    local step = rxp and rxp.currentGuide and rxp.currentGuide.steps[index]
    ---@type GFListedLine[]
    local lines = {}
    for _, each in ipairs(step and textsOf(rxp, step) or {}) do
        local text, icon = each.text, each.icon
        local sign, color = lineSign(each.element), Theme.colors.muted
        if sign then
            icon, color = Theme.SignName(sign), select(2, Theme.Sign(sign))
        end
        if isHint(each.element) then
            text = Theme.InColor(text, Theme.colors.hint)
        else
            icon = icon or "dot-small"
        end
        lines[#lines + 1] = { text = text, icon = icon, color = color }
    end
    -- Names of items and quests arrive from the server a little later.
    if #lines == 0 then
        lines[1] = { text = step and travelText(step) or "...", color = Theme.colors.muted }
    end
    return lines, step ~= nil and step.active == true
end

function RestedXP.GetStepText(index)
    local lines, isActive = RestedXP.GetStepLines(index)
    ---@type string[]
    local texts = {}
    for i, line in ipairs(lines) do
        texts[i] = (line.icon and ns.Theme.InlineMedia(line.icon, line.color) .. " " or "") .. line.text
    end
    return table.concat(texts, "\n"), isActive
end

--- The current step wants a flight the character cannot take.
---@return GFFlightPoint|nil place
---@return fun()|nil Finish  for when the character got there on foot
function RestedXP.GetDetour()
    local rxp = getRXP()
    local steps = rxp and rxp.currentGuide and rxp.currentGuide.steps
    local _, index = RestedXP.GetActive()
    for _, element in ipairs(steps and index and steps[index] and steps[index].elements or {}) do
        local place = not (element.completed or element.skip) and RestedXP.MissingFlight(element)
        if place then
            return place, function() tick(rxp, element, true) end
        end
    end
    return nil, nil
end

function RestedXP.GetDiscards()
    ---@type number[]
    local items = {}
    local rxp = getRXP()
    local guide = rxp and rxp.currentGuide
    local _, current = RestedXP.GetActive()
    for index = 1, current and guide and not guide.empty and guide.steps and math.min(current, #guide.steps) or 0 do
        for _, element in ipairs(guide.steps[index].elements or {}) do
            if element.tag == "destroy" and type(element.id) == "number" then
                items[#items + 1] = element.id
            end
        end
    end
    return items
end

function RestedXP.SetStep(index)
    local rxp = getRXP()
    local steps = rxp and rxp.currentGuide and rxp.currentGuide.steps
    if steps and steps[index] and type(rxp.SetStep) == "function" then
        steps[index].completed, overGuide = nil, nil
        rxp.SetStep(index)
    end
end

function RestedXP.GoToStep(direction)
    local rxp = getRXP()
    local steps = rxp and rxp.currentGuide and rxp.currentGuide.steps
    local _, index = RestedXP.GetActive()
    if not (steps and index and type(rxp.SetStep) == "function") then
        return
    end
    index = index + direction
    -- RestedXP passes over steps that run alongside; going back must do the same.
    while direction < 0 and steps[index] and steps[index].sticky do
        index = index - 1
    end
    if index >= 1 then
        if steps[index] then
            steps[index].completed = nil
        end
        rxp.SetStep(index)
    end
end

local stow = ns.Closet.Stow
local hidesWorldPins, hidesMinimapPins, isWatchingPins = false, false, false

--- RestedXP draws its numbers anew all the time. They are taken off right after that.
---@param rxp table
local function removePins(rxp)
    local pins = LibStub and LibStub("HereBeDragons-Pins-2.0", true)
    if pins and hidesWorldPins then
        pins:RemoveAllWorldMapIcons(rxp)
    end
    if pins and hidesMinimapPins then
        pins:RemoveAllMinimapIcons(rxp)
    end
    local canvas = hidesWorldPins and WorldMapFrame and WorldMapFrame.GetCanvas and WorldMapFrame:GetCanvas()
    for _, child in ipairs(canvas and { canvas:GetChildren() } or {}) do
        -- RestedXP's lines. It shows them again on every other map, but keeps them transparent.
        if child.lineData and child.render then
            child:SetAlpha(0)
            child:EnableMouse(false)
        end
    end
end

---@param rxp table
---@param areWorldPinsVisible boolean
---@param areMinimapPinsVisible boolean
local function showPins(rxp, areWorldPinsVisible, areMinimapPinsVisible)
    if type(rxp.UpdateMap) ~= "function" then
        return
    end
    if not isWatchingPins then
        isWatchingPins = true
        hooksecurefunc(rxp, "UpdateMap", function(isDrawn)
            if isDrawn then
                removePins(rxp)
            end
        end)
    end
    local isBack = hidesWorldPins and areWorldPinsVisible or hidesMinimapPins and areMinimapPinsVisible
    hidesWorldPins, hidesMinimapPins = not areWorldPinsVisible, not areMinimapPinsVisible
    removePins(rxp)
    if isBack then
        rxp.UpdateMap()
    end
end

-- What RestedXP says about its guide, as its own switches name it: the chat lines about its target macro, the sound for
-- a unit it found, and what it tells the party about steps. Its warning about drowning and replies to commands stay.
local QUIET = {
    notifyOnTargetUpdates = false,
    soundOnFind = "none",
    enableFlyStepAnnouncements = false,
    enableCompleteStepAnnouncements = false,
    enableCollectStepAnnouncements = false,
}
---@type table<table, table<string, any>> What the player chose, by profile.
local chosenSounds = {}

---@param rxp table
---@param isAudible boolean
local function setAudible(rxp, isAudible)
    local profile = rxp.settings and rxp.settings.profile
    if type(profile) ~= "table" then
        return
    end
    if isAudible then
        for owner, chosen in pairs(chosenSounds) do
            for key, quiet in pairs(QUIET) do
                -- Anything else was changed by the player in the meantime.
                if owner[key] == quiet then
                    owner[key] = chosen[key]
                end
            end
        end
        chosenSounds = {}
        return
    end
    local chosen = chosenSounds[profile] or {}
    for key, quiet in pairs(QUIET) do
        if not chosenSounds[profile] or profile[key] ~= quiet then
            chosen[key], profile[key] = profile[key], quiet
        end
    end
    chosenSounds[profile] = chosen
end

-- Its arrow also tells the chat when the goal lies on another continent. That stays away with the arrow itself.
local isArrowQuiet = true
---@type table|nil What is guarded already.
local guardedComms

---@param rxp table|nil
local function guardArrow(rxp)
    local comms = type(rxp) == "table" and rxp.comms
    local say = type(comms) == "table" and comms.PrettyPrint
    if type(say) ~= "function" or guardedComms == comms then
        return
    end
    guardedComms = comms
    comms.PrettyPrint = function(text, reason, ...)
        if isArrowQuiet and reason ~= nil and reason == _G.ERR_TAXINOSUCHPATH then
            return
        end
        return say(text, reason, ...)
    end
end
guardArrow(_G.RXP)

--- RestedXP takes the flight of a step by itself as soon as the flight map opens. Where to fly is the player's choice, or
--- that of the switch in GuideFusion. Its own switch would also stop it from noticing that a flight was taken.
local function guardFlights()
    local rxp = _G.RXP
    local functions = type(rxp) == "table" and rxp.functions
    local fly = type(functions) == "table" and functions.fly
    if type(fly) ~= "function" then
        return
    end
    functions.fly = function(element, event, ...)
        if type(element) == "table" and event == "TAXIMAP_OPENED" then
            return
        end
        return fly(element, event, ...)
    end
end
guardFlights()

-- RestedXP saves these switches. It gets the player's own back before that, so nothing stays changed without GuideFusion.
local logout = CreateFrame("Frame")
logout:RegisterEvent("PLAYER_LOGOUT")
logout:SetScript("OnEvent", function()
    local rxp = _G.RXP
    if type(rxp) == "table" then
        setAudible(rxp, true)
    end
end)

function RestedXP.SetVisible(isWindowVisible, isArrowVisible, areButtonsVisible, areWorldPinsVisible, areMinimapPinsVisible)
    local rxp = getRXP()
    if not rxp or rxp.isOwn then
        return
    end
    setAudible(rxp, isWindowVisible)
    isArrowQuiet = not isArrowVisible
    guardArrow(rxp)
    stow(rxp.RXPFrame, isWindowVisible)
    stow(rxp.arrowFrame, isArrowVisible)
    showPins(rxp, areWorldPinsVisible, areMinimapPinsVisible)
    local items, targets = rxp.activeItemWindow, rxp.targeting and rxp.targeting.activeTargetWindow
    stow(items and items.frame, areButtonsVisible)
    stow(targets and targets.frame, areButtonsVisible)
    -- The button beside the world map that clears the quest log.
    stow(rxp.orphans and rxp.orphans.button, isWindowVisible)
    -- The second generation of RestedXP's window, if the player chose it.
    local second = rxp.v2
    if second and type(second.GetGuideWindowAnchorFrame) == "function" then
        local ok, window = pcall(second.GetGuideWindowAnchorFrame, second)
        stow(ok and window or nil, isWindowVisible)
        local steps = _G["RXPActiveStepsFrame" .. UnitName("player")]
        stow(steps and steps.frame, isWindowVisible)
    end
    -- The steps of the group. The window comes and goes with it.
    local group = second and second.state and second.state.activePartyStepFrame
    if group then
        stow(group.frame, isWindowVisible)
    end
end

--- While the guide of another addon leads, RestedXP goes on with its own one unseen. It would accept the quests of that one.
local function guardAccepting()
    local rxp = getRXP()
    local wants = rxp and rxp.QuestAutoAccept
    if type(wants) ~= "function" then
        return
    end
    rxp.QuestAutoAccept = function(...)
        local active = ns.Sources.GetActive()
        if active and active.sourceId ~= RestedXP.id then
            return nil
        end
        return wants(...)
    end
end
guardAccepting()

-- Shared with Sources/RestedXPRoutes.lua.
---@class GFRestedXPAccess
ns.RestedXP = {
    source = RestedXP,
    GetRXP = getRXP,
    LiveGuide = liveGuide,
    WithoutSideEffects = withoutSideEffects,
    DungeonNames = dungeonNames,
    IsRoutePoint = isRoutePoint,
    ReadNodes = readNodes,
    StepText = stepText,
    ReadOrder = readOrder,
    QuestsOf = questsOf,
}

ns.Sources.Register(RestedXP)
