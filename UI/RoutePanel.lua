local _, ns = ...

local L, Theme, Routes, QuestData, Adapter = ns.L, ns.Theme, ns.Routes, ns.QuestData, ns.RouteAdapter

-- Left column while a route is adapted: what to leave out, dungeons, own quests.
---@class GFRoutePanel
---@field route GFRoute|nil
---@field query string
---@field onChange fun(before: GFRoute, text: string)  the route changed
---@field isDirty boolean      there is something to lose
---@field isLeaving boolean    asking whether to discard the changes
---@field armedAt number|nil   first click on "delete"
---@field onRefresh fun() only the list changed
---@field onLeave fun()
---@field onDelete fun(route: GFRoute)
local Panel = {}
Panel.__index = Panel
ns.RoutePanel = Panel

---@type GFCut[]
local CUTS = { "none", "grey", "green" }
---@type GFOmitReason[]
local REASONS = { "grey", "green", "optional", "group", "missing", "blocked", "manual", "dungeon", "noDungeon", "level", "travel", "way",
    "settled", "done" }
-- Quests left out for these reasons can be taken back in.
---@type table<string, boolean>
local CAN_ADD = { grey = true, green = true, missing = true, blocked = true, manual = true, optional = true, group = true }
local TAB_HEIGHT, TAB_PADDING, STEP_INDENT = 30, 12, 24
local DOUBLE_CLICK_SECONDS, DISARM_SECONDS = 0.5, 5

---@param parent Frame|table
---@param width number
---@return GFRoutePanel
function Panel.New(parent, width)
    local self = setmetatable({ query = "", isDirty = false, isLeaving = false }, Panel)
    self.frame = Theme.SearchField(parent, width - 6, L.SEARCH_QUEST, function(query)
        if query ~= self.query then
            self.query, self.isLeaving = query, false
            self.isNewSearch = true
            self.onRefresh()
        end
    end)
    self.box = self.frame.box
    self.frame:Hide()
    ---@type "change"|"omitted", table<string, boolean>
    self.tab, self.opened = "change", {}
    self.tabs = Theme.Tabs(parent, TAB_HEIGHT, TAB_PADDING, {
        { key = "change", text = L.TAB_CHANGE }, { key = "omitted", text = L.TAB_OMITTED, note = L.TAB_OMITTED_NOTE },
    }, function(tab)
        self.tab, self.isLeaving = tab, false
        self.isNewSearch = true
        self.onRefresh()
    end)
    self.tabs.frame:Hide()
    return self
end

---@param route GFRoute|nil
function Panel:SetRoute(route)
    self.route, self.query, self.armedAt = route, "", nil
    self.tab, self.opened = "change", {}
    self.tabs.frame:SetShown(route ~= nil)
    self.isDirty, self.isLeaving = false, false
    self.box:SetText("")
    self.box:ClearFocus()
    if route then
        QuestData.Prepare(function()
            if self.route and self.query ~= "" then
                self.onRefresh()
            end
        end)
    end
end

--- Shows what belongs above the list.
---@return number  space it needs
function Panel:PlaceHead()
    local route = self.route
    self.frame:SetShown(route ~= nil and self.tab == "change" and QuestData.IsAvailable())
    if not route then
        return 0
    end
    local count, button = self:OmittedCount(), self.tabs.buttons.omitted
    button.label:SetText(count > 0 and L.TAB_OMITTED .. "  " .. count or L.TAB_OMITTED)
    button:SetWidth(math.ceil(button.label:GetStringWidth()) + TAB_PADDING * 2)
    self.tabs.Select(self.tab)
    return TAB_HEIGHT + 8 + (self.frame:IsShown() and self.frame:GetHeight() + 8 or 0)
end

---@param id number
---@return string
local function questName(id)
    return QuestData.Name(id) or C_QuestLog.GetQuestInfo and C_QuestLog.GetQuestInfo(id) or ("Quest " .. id)
end
Panel.QuestName = questName

---@param id number
---@return string
local function questText(id)
    local level, name = QuestData.Level(id), questName(id)
    return level and ("[%d] %s"):format(level, name) or name
end

--- Changes the route. The state before is handed on, so the change can be undone.
---@param text string  what is done, for the message
---@param change fun(route: GFRoute)
function Panel:Change(text, change)
    local before = Routes.Copy(self.route)
    change(self.route)
    self.isDirty = true
    self.onChange(before, text)
end

---@param id number
function Panel:Add(id)
    self:Change(L.ADDED:format(questName(id)), function(route) Routes.AddQuest(route, id) end)
end

---@param id number
function Panel:Remove(id)
    self:Change(L.REMOVED:format(questName(id)), function(route) Routes.RemoveQuest(route, id) end)
end

--- Leaves at once, or asks first if something would be lost.
function Panel:RequestLeave()
    if self.isDirty and not self.isLeaving then
        self.isLeaving = true
        self.query = ""
        self.box:SetText("")
        self.onRefresh()
    else
        self.onLeave()
    end
end

---@return GFListRow[]
function Panel:LeaveRows()
    return {
        { text = L.DISCARD_QUESTION, isSection = true },
        {
            text = L.KEEP_EDITING, icon = "back",
            onClick = function()
                self.isLeaving = false
                self.onRefresh()
            end,
        },
        { text = L.DISCARD, icon = "close", iconColor = Theme.kinds.complete, color = Theme.kinds.complete,
            onClick = self.onLeave },
    }
end

---@return GFListRow[]
function Panel:SearchRows()
    local facts = Adapter.Facts()
    local inside = Routes.QuestsIn(self.route)
    local found, hasMore = QuestData.Search(self.query, function(id) return not facts.IsDone(id) end)
    ---@type GFListRow[], GFListRow[]
    local rows, present = {}, {}
    for _, id in ipairs(found) do
        if inside[id] then
            present[#present + 1] = {
                text = questText(id), note = L.CLICK_REMOVE, icon = "done", iconColor = Theme.colors.done,
                tail = L.REMOVE, onClick = function() self:Remove(id) end,
            }
        else
            if #rows == 0 then
                rows[1] = { text = L.ADD_QUEST, isSection = true }
            end
            rows[#rows + 1] = {
                text = questText(id), note = L.CLICK_ADD, icon = "plus", iconColor = Theme.colors.accent,
                onClick = function() self:Add(id) end,
            }
        end
    end
    if #present > 0 then
        rows[#rows + 1] = { text = L.IN_ROUTE, isSection = true }
        for _, row in ipairs(present) do
            rows[#rows + 1] = row
        end
    end
    if #found == 0 then
        rows[1] = { text = QuestData.IsPrepared() and L.SEARCH_NONE or L.SEARCH_WAIT, isHint = true }
    elseif hasMore then
        rows[#rows + 1] = { text = L.SEARCH_MORE, isHint = true }
    end
    return rows
end

---@param rows GFListRow[]
function Panel:AddDungeonRows(rows)
    local route = self.route
    local tags, others = Routes.GuideDungeons(route), Routes.OtherDungeons(route)
    if #tags + #others == 0 then
        return
    end
    rows[#rows + 1] = { text = L.DUNGEONS, isSection = true }
    ---@param name string
    ---@param isOn boolean
    ---@param note string|nil
    ---@param change fun(route: GFRoute)
    local function addSwitch(name, isOn, note, change)
        rows[#rows + 1] = {
            text = name, note = note, icon = isOn and "box-on" or "box",
            iconColor = isOn and Theme.colors.accent or Theme.colors.muted,
            onClick = function() self:Change((isOn and L.REMOVED or L.ADDED):format(name), change) end,
        }
    end
    for _, tag in ipairs(tags) do
        local isOn = route.options.dungeons[tag] == true
        addSwitch(Adapter.DungeonName(tag), isOn, nil, function(edited)
            edited.options.dungeons[tag] = not isOn or nil
            Routes.Replan(edited)
        end)
    end
    for _, dungeon in ipairs(others) do
        local isOn = tContains(route.dungeons, dungeon.area)
        addSwitch(dungeon.name, isOn, L.LEVEL:format(dungeon.level), function(edited)
            Routes.SetDungeon(edited, dungeon.area, not isOn)
        end)
    end
end

--- Group quests of the guide, all in one go.
---@param rows GFListRow[]
function Panel:AddGroupRow(rows)
    local route = self.route
    if not Routes.HasGroupQuests(route) then
        return
    end
    local isOn = route.options.groupQuests == true
    rows[#rows + 1] = { text = L.IDEAL_GROUP, isSection = true }
    rows[#rows + 1] = {
        text = L.IDEAL_GROUP_QUESTS, note = L.IDEAL_GROUP_QUESTS_NOTE, icon = isOn and "box-on" or "box",
        iconColor = isOn and Theme.colors.accent or Theme.colors.muted,
        onClick = function()
            self:Change((isOn and L.REMOVED or L.ADDED):format(L.GROUP_group), function(edited)
                edited.options.groupQuests = not isOn or nil
                Routes.Replan(edited)
            end)
        end,
    }
end

---@param step GFStep
---@return string icon
local function signOf(step)
    return #step.turnins > 0 and "turnin" or #step.accepts > 0 and "accept" or #step.completes > 0 and "objective"
        or step.isTravel and "flight" or "waypoint"
end

--- What was left out and why: the quests with their steps, then steps without a quest.
---@return GFListRow[]
function Panel:OmittedRows()
    local route = self.route
    ---@type table<GFOmitReason, { quests: number[], steps: table<number, GFOmitted[]>, count: number }>
    local groups = {}
    ---@param reason GFOmitReason
    ---@param quest number  0: steps without a quest
    ---@return table group
    local function groupOf(reason, quest)
        local group = groups[reason]
        if not group then
            group = { quests = {}, steps = {}, count = 0 }
            groups[reason] = group
        end
        if not group.steps[quest] then
            group.steps[quest] = {}
            group.quests[#group.quests + 1] = quest
        end
        return group
    end
    for _, item in ipairs(route.dropped) do
        groupOf(item.reason, item.id)
    end
    for _, omitted in ipairs(route.omitted or {}) do
        local quest = omitted.quest or 0
        local group = groupOf(omitted.reason, quest)
        group.count = group.count + 1
        table.insert(group.steps[quest], omitted)
    end

    ---@type GFListRow[]
    local rows = {}
    ---@param omitted GFOmitted
    ---@param indent number
    local function addStep(omitted, indent)
        local step = omitted.step
        local chapter = route.chapterNames[step.chapter]
        rows[#rows + 1] = {
            text = Adapter.StepText(step) or L.STEP_UNNAMED, icon = signOf(step), indent = indent,
            color = Theme.colors.muted, note = (chapter and chapter .. "\n" or "") .. L["REASON_" .. omitted.reason],
        }
    end
    local isFirst = true
    for _, reason in ipairs(REASONS) do
        local group = groups[reason]
        if group then
            local isOpen = self.opened[reason]
            if isOpen == nil then
                isOpen = isFirst
            end
            isFirst = false
            rows[#rows + 1] = {
                text = L["REASON_" .. reason], label = L["GROUP_" .. reason], isGroup = true, isOpen = isOpen,
                tail = tostring(math.max(group.count, #group.quests)), note = L["REASON_" .. reason],
                onClick = function()
                    self.opened[reason] = not isOpen
                    self.onRefresh()
                end,
            }
            for _, quest in ipairs(isOpen and group.quests or {}) do
                if quest > 0 then
                    local canAdd = CAN_ADD[reason]
                    local needsMore = reason == "missing" or reason == "blocked"
                    rows[#rows + 1] = {
                        text = questText(quest), icon = canAdd and "plus" or "done",
                        hoverColor = canAdd and Theme.colors.accent or nil,
                        note = L["REASON_" .. reason] .. (canAdd and "\n" .. (needsMore and L.CLICK_KEEP_CHAIN or L.CLICK_KEEP) or ""),
                        onClick = canAdd and function() self:Add(quest) end or nil,
                    }
                end
                for _, omitted in ipairs(group.steps[quest]) do
                    addStep(omitted, quest > 0 and STEP_INDENT or 0)
                end
            end
        end
    end
    if #rows == 0 then
        rows[1] = { text = L.OMITTED_NONE, isHint = true }
    end
    return rows
end

--- How many steps are left out. Older routes only know the quests.
---@return number
function Panel:OmittedCount()
    return self.route.omitted and #self.route.omitted or #self.route.dropped
end

--- Deleting takes two clicks, but not an accidental double click.
---@return GFListRow
function Panel:DeleteRow()
    local armedAt = self.armedAt
    return {
        text = armedAt and L.ROUTE_DELETE_SURE or L.ROUTE_DELETE, isHeader = true, icon = "close",
        color = armedAt and Theme.kinds.complete or Theme.colors.muted,
        iconColor = armedAt and Theme.kinds.complete or nil,
        onClick = function()
            if not armedAt then
                local now = GetTime()
                self.armedAt = now
                self.onRefresh()
                C_Timer.After(DISARM_SECONDS, function()
                    if self.armedAt == now and self.route then
                        self.armedAt = nil
                        self.onRefresh()
                    end
                end)
            elseif GetTime() - armedAt >= DOUBLE_CLICK_SECONDS then
                self.onDelete(self.route)
            end
        end,
    }
end

---@return GFListRow[]
function Panel:Rows()
    local route = self.route
    if self.isLeaving then
        return self:LeaveRows()
    elseif self.tab == "omitted" then
        return self:OmittedRows()
    elseif self.query ~= "" then
        return self:SearchRows()
    end
    ---@type GFListRow[]
    local rows = {
        { text = L.OUTDATED, isSection = true },
    }
    for _, cut in ipairs(CUTS) do
        local isOn = route.options.cut == cut
        rows[#rows + 1] = {
            text = L["CUT_" .. cut], icon = isOn and "dot" or "ring",
            iconColor = isOn and Theme.colors.accent or Theme.colors.muted,
            onClick = function()
                if not isOn then
                    self:Change(L["CUT_" .. cut], function(edited)
                        edited.options.cut = cut
                        Routes.Replan(edited)
                    end)
                end
            end,
        }
    end
    self:AddDungeonRows(rows)
    self:AddGroupRow(rows)

    local wanted = Routes.Wanted(route)
    if #wanted > 0 or not QuestData.IsAvailable() then
        rows[#rows + 1] = { text = L.OWN_QUESTS, isSection = true }
    end
    if not QuestData.IsAvailable() then
        rows[#rows + 1] = { text = L.NEEDS_QUESTIEDB, isHint = true }
    end
    for _, id in ipairs(wanted) do
        rows[#rows + 1] = {
            text = questText(id), note = L.CLICK_REMOVE, icon = "accept", iconColor = Theme.colors.accent,
            tail = L.REMOVE, onClick = function() self:Remove(id) end,
        }
    end
    if not route.isDraft then
        rows[#rows + 1] = self:DeleteRow()
    end
    return rows
end
