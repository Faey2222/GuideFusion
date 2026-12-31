local _, ns = ...

local Access, Adapter, Routes = ns.RestedXP, ns.RouteAdapter, ns.Routes

-- Third part of the RestedXP adapter: names guides and steps so that another player with the
-- same guide finds them in their own copy. No text of a guide ever leaves this computer.

local PRINT_BYTES = 5
-- The group window asks again and again which guide the others follow.
local LOOKUP_SECONDS = 2

---@class GFPlaceInGuide
---@field guide string     print of the guide, "" without one; "R" and an id for a guide of the group
---@field chapter number
---@field line number      number of the step inside its chapter
---@field mark string      for steps the player added
---@field step number      as shown
---@field total number

---@type table<string, string>
local prints = {}

---@param text string
---@return string
local function signOf(text)
    if not prints[text] then
        prints[text] = (ns.Cipher.Sha256(text):sub(1, PRINT_BYTES):gsub(".", function(byte)
            return ("%02x"):format(byte:byte())
        end))
    end
    return prints[text]
end

--- Short sign for a guide. Two players only have the same one with the same guide in the same version.
---@param ref GFGuideRef
---@return string|nil  nil for routes made by GuideFusion
function Adapter.Print(ref)
    local reader = Adapter.readers[ref.sourceId]
    ---@type string
    local text
    if reader then
        text = reader.Identify(ref)
    else
        local rxp = Access.GetRXP()
        local guide = rxp and Access.LiveGuide(rxp, ref)
        if not guide or guide.gfroute then
            return nil
        end
        text = table.concat({ (tostring(guide.group):gsub("^[%*%+]", "")), tostring(guide.name), tostring(guide.version) }, "\n")
    end
    return signOf(text)
end

--- Sign of a route both players can have: one made for the group, or one another addon has put in order.
---@param route GFRoute
---@return string|nil
local function routeSign(route)
    local id = route.share or route.origin and signOf(route.origin)
    return id and "R" .. id or nil
end

---@param place GFPlaceInGuide
---@return GFGuideRef|nil
local function lookUp(place)
    if place.guide:sub(1, 1) ~= "R" then
        local known = Adapter.Prints()[place.guide]
        if known then
            return known
        end
        -- Guides beside the levels are no base for others, but can be followed together as well.
        for _, source in ipairs(ns.Sources.Available()) do
            for _, ref in ipairs(Adapter.readers[source.id] and source.GetGuides() or {}) do
                if Adapter.Print(ref) == place.guide then
                    return ref
                end
            end
        end
        return nil
    end
    for _, route in pairs(Routes.list) do
        if routeSign(route) == place.guide then
            return Adapter.RefOf(route, route.share and place.chapter or 1)
        end
    end
    -- Not started here yet, but the other addon offers it.
    for _, source in ipairs(ns.Sources.Available()) do
        for _, ref in ipairs(source.isCatalog and source.GetGuides() or {}) do
            if "R" .. signOf(ref.id) == place.guide then
                return ref
            end
        end
    end
    return nil
end

---@type table<string, { ref: GFGuideRef|nil, till: number }>
local lookups = {}

--- The player's own copy of a guide somebody else follows.
---@param place GFPlaceInGuide
---@return GFGuideRef|nil
function Adapter.RefOfPlace(place)
    local key, now = place.guide .. ":" .. place.chapter, GetTime()
    if not lookups[key] or lookups[key].till < now then
        lookups[key] = { ref = lookUp(place), till = now + LOOKUP_SECONDS }
    end
    return lookups[key].ref
end

--- Every guide the character could share, by its print.
---@return table<string, GFGuideRef>
function Adapter.Prints()
    ---@type table<string, GFGuideRef>
    local known = {}
    for _, ref in ipairs(ns.Sources.GetBases()) do
        local print = Adapter.Print(ref)
        if print then
            known[print] = ref
        end
    end
    return known
end

--- Tells an added step from all others.
---@param step GFStep
---@return string
local function markOf(step)
    if not step.own then
        return ""
    end
    local parts = { step.own }
    for _, list in ipairs({ step.accepts, step.completes, step.turnins }) do
        parts[#parts + 1] = table.concat(list, "+")
    end
    return (table.concat(parts, "_"):gsub("[^%w%+_]", ""))
end

local STEP_LISTS = { { "a", "accepts" }, { "c", "completes" }, { "t", "turnins" } }

--- Everyone gets a route of another addon made for their own character, without what is done already.
--- So its steps have no common numbers, and are told apart by their quests: "a12+13", or "e" and "o" without any.
---@param step GFStep
---@return string mark
---@return boolean hasQuests
local function questMark(step)
    local parts = {}
    for _, list in ipairs(STEP_LISTS) do
        local ids = step[list[2]]
        parts[#parts + 1] = #ids > 0 and list[1] .. table.concat(ids, "+") or nil
    end
    if #parts == 0 then
        return step.raw.gfdungeon and "e" or "o", false
    end
    return table.concat(parts, "_"), true
end

--- Finds such a step in the player's own route.
---@param route GFRoute
---@param place GFPlaceInGuide
---@return number|nil index
---@return boolean isSame  false if only something else about the same quest is there
local function findByQuests(route, place)
    ---@type table<string, boolean>, table<number, boolean>, boolean
    local tasks, quests, hasQuests = {}, {}, false
    for part in place.mark:gmatch("[^_]+") do
        for id in part:gmatch("%d+") do
            tasks[part:sub(1, 1) .. id], quests[tonumber(id)], hasQuests = true, true, true
        end
    end
    ---@type number|nil, number|nil
    local near, last
    local count = 0
    for i, entry in ipairs(route.entries) do
        for _, list in ipairs(hasQuests and STEP_LISTS or {}) do
            for _, id in ipairs(entry.step[list[2]]) do
                if tasks[list[1] .. id] then
                    return i, true
                end
                near = near or quests[id] and i or nil
            end
        end
        if not hasQuests and questMark(entry.step) == place.mark then
            last, count = i, count + 1
            if count == place.line then
                return i, true
            end
        end
    end
    return near or last, false
end

--- Set if the character follows a guide of another addon.
---@return GFStepReader|nil
---@return GFGuideRef|nil lead
local function otherReader()
    local lead = ns.Sources.GetActive()
    if lead and lead.sourceId ~= Access.source.id then
        return Adapter.readers[lead.sourceId], lead
    end
    return nil, nil
end

--- Where the player is in the running guide.
---@return GFPlaceInGuide|nil
function Adapter.Place()
    local reader, lead = otherReader()
    if lead then
        return reader and reader.Place(Adapter.Print(lead) or "") or nil
    end
    local rxp = Access.GetRXP()
    local guide = rxp and rxp.currentGuide
    local ref, index = Access.source.GetActive()
    local current = guide and guide.steps and index and guide.steps[index]
    if not (ref and current) then
        return nil
    end
    ---@type GFPlaceInGuide
    local place = { guide = "", chapter = 1, line = 0, mark = "", step = index, total = #guide.steps }
    local route = guide.gfroute and Routes.list[guide.gfroute]
    if route then
        place.guide = routeSign(route) or ""
        if not route.share then
            ---@type table<string, number>
            local seen = {}
            for _, entry in ipairs(route.origin and route.entries or {}) do
                local mark, hasQuests = questMark(entry.step)
                seen[mark] = (seen[mark] or 0) + 1
                if entry.step.uid == current.stepId then
                    place.mark, place.line = mark, hasQuests and 1 or seen[mark]
                    break
                end
            end
            return place
        end
        local line = 0
        for _, entry in ipairs(route.entries) do
            local step = entry.step
            line = step.chapter == guide.gfchapter and step.line or line
            if step.uid == current.stepId then
                place.chapter = step.chapter
                place.line, place.mark = line, markOf(step)
                break
            end
        end
        return place
    end
    place.guide = Adapter.Print(ref) or ""
    place.line = type(current.stepId) == "number" and current.stepId - (tonumber(guide.guideId) or 0) or 0
    return place
end

---@class GFFoundPlace
---@field ahead number       steps between the player and the place, below 0 behind
---@field text string|nil    what the player's own guide says there
---@field brief string|nil   the same in a few names, if that is enough
---@field uid number|nil     of the step, in routes made by GuideFusion
---@field isSame boolean     false if the player has no such step: then this is the nearest one
---@field isMissing boolean|nil  there is not even one nearby

--- Finds the place of someone else in the running guide.
---@param place GFPlaceInGuide
---@return GFFoundPlace|nil  nil if that is another guide
function Adapter.FindPlace(place)
    local own = Adapter.Place()
    if not own or own.guide == "" or own.guide ~= place.guide then
        return nil
    end
    local reader = otherReader()
    if reader then
        return reader.FindPlace(place)
    end
    local guide = Access.GetRXP().currentGuide
    ---@type number, number, table|nil, table<number, number>
    local mine, theirs, found, uids = 0, 0, nil, {}
    ---@param index number
    ---@param chapter number
    ---@param line number|nil
    ---@param mark string
    ---@param raw table
    local function look(index, chapter, line, mark, raw)
        local isSame = chapter == place.chapter and mark == place.mark and (mark ~= "" or line == place.line)
        -- Someone of another class may have steps that do not exist here: then the last one before counts.
        if isSame or theirs == 0 and index == 1 or not (found and found.isSame) and line and mark == ""
            and (chapter < place.chapter or chapter == place.chapter and line <= place.line) then
            theirs, found = index, { raw = raw, isSame = isSame }
        end
    end
    local route = guide.gfroute and Routes.list[guide.gfroute]
    if route and not route.share then
        local index, isSame = findByQuests(route, place)
        for i, entry in ipairs(route.entries) do
            mine = entry.step.uid == guide.steps[own.step].stepId and i or mine
        end
        local step = index and route.entries[index].step
        local text, brief
        if step and isSame then
            text, brief = Adapter.StepText({ raw = step.raw })
        end
        return {
            ahead = index and index - mine or 0, uid = step and step.uid or nil, isSame = isSame, isMissing = not index or nil,
            text = text, brief = brief,
        }
    elseif guide.gfroute then
        local current = guide.steps[own.step].stepId
        for i, entry in ipairs(Routes.list[guide.gfroute].entries) do
            local step = entry.step
            mine = step.uid == current and i or mine
            look(i, step.chapter, step.line, markOf(step), step.raw)
            uids[i] = step.uid
        end
    else
        mine = own.step
        for i, step in ipairs(guide.steps) do
            look(i, 1, type(step.stepId) == "number" and step.stepId - (tonumber(guide.guideId) or 0) or nil, "", step)
        end
    end
    local isSame = found ~= nil and found.isSame
    local text, brief
    if found and isSame then
        text, brief = Adapter.StepText({ raw = found.raw })
    end
    return {
        ahead = theirs - mine, uid = uids[theirs], isSame = isSame,
        text = text, brief = brief,
    }
end

--- Number of a found step in the running chapter.
---@param found GFFoundPlace
---@return number|nil  nil if it lies in another chapter
function Adapter.StepOf(found)
    local own = Adapter.Place()
    if not own then
        return nil
    end
    local guide = not otherReader() and Access.GetRXP().currentGuide
    if not guide or not guide.gfroute then
        return own.step + found.ahead
    end
    for i, step in ipairs(guide.steps) do
        if step.stepId == found.uid then
            return i
        end
    end
    return nil
end

local TASK_LETTERS = { accept = "a", complete = "c", turnin = "t" }

--- Quests the current step is about.
---@return GFSyncTask[]
function Adapter.CurrentTasks()
    local reader, lead = otherReader()
    if lead then
        return reader and reader.CurrentTasks() or {}
    end
    local rxp = Access.GetRXP()
    local guide = rxp and rxp.currentGuide
    local _, index = Access.source.GetActive()
    local step = guide and guide.steps and index and guide.steps[index]
    ---@type GFSyncTask[], table<string, boolean>
    local tasks, isListed = {}, {}
    for _, element in ipairs(step and step.elements or {}) do
        local kind, id = TASK_LETTERS[element.tag], element.questId
        if kind and type(id) == "number" and not isListed[kind .. id] then
            isListed[kind .. id] = true
            tasks[#tasks + 1] = { kind = kind, id = id }
        end
    end
    return tasks
end

---@class GFOutline
---@field guide string
---@field steps number
---@field quests number[]  sorted

---@type GFOutline|nil, table|nil
local outline, outlineOf

--- All quests of the running guide. The same guide may differ from character to character.
---@return GFOutline|nil  nil without a guide others can have
function Adapter.Outline()
    local place = Adapter.Place()
    if not place or place.guide == "" then
        return nil
    end
    local reader = otherReader()
    ---@type table|nil, table|nil, table|nil
    local guide, route, content
    ---@type number, fun(add: fun(id: any))|nil
    local count, read = 0, nil
    if reader then
        content, count, read = reader.Content()
    else
        guide = Access.GetRXP().currentGuide
        route = guide.gfroute and Routes.list[guide.gfroute]
        content = route and route.entries or guide.steps
        count = #content
    end
    if outline and outlineOf == content and outline.guide == place.guide then
        return outline
    end
    ---@type table<number, boolean>, number[]
    local isListed, quests = {}, {}
    ---@param id any
    local function add(id)
        if type(id) == "number" and not isListed[id] then
            isListed[id] = true
            quests[#quests + 1] = id
        end
    end
    if read then
        read(add)
    end
    for _, each in ipairs(not read and content or {}) do
        for _, list in ipairs(route and STEP_LISTS or {}) do
            for _, id in ipairs(each.step[list[2]]) do
                add(id)
            end
        end
        for _, element in ipairs(not route and each.elements or {}) do
            add(TASK_LETTERS[element.tag] and element.questId)
        end
    end
    table.sort(quests)
    outline, outlineOf = { guide = place.guide, steps = count, quests = quests }, content
    return outline
end

--- Goes to the place of someone else, if the running guide is the same.
---@param place GFPlaceInGuide
---@return boolean
function Adapter.GoTo(place)
    local found, own = Adapter.FindPlace(place), Adapter.Place()
    if not (found and own) or found.isMissing then
        return false
    elseif found.ahead == 0 then
        return true
    end
    local reader = otherReader()
    if reader then
        return reader.GoTo(own.step + found.ahead)
    end
    local guide = Access.GetRXP().currentGuide
    if guide.gfroute then
        return (Adapter.Activate(Routes.list[guide.gfroute], found.uid))
    end
    Access.source.SetStep(own.step + found.ahead)
    return true
end
