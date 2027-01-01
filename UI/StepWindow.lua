local _, ns = ...

local L, Theme, Sources, Settings = ns.L, ns.Theme, ns.Sources, ns.Settings
local Floating = ns.Floating

-- The window for questing: what to do now, what runs alongside, what comes next. It takes
-- the place of the guide addon's own window, which keeps working in the background.
-- Three views: "full" with all steps of the guide, "compact" with the next ones, "ultra"
-- with nothing but the task and, below it, where in the guide and the world it belongs.
---@class GFStepWindow
---@field frame Frame|table|nil
---@field signature string|nil
---@field scroll number      how far the current step is scrolled
---@field range number       how far it can be
---@field bodyTop number     where it begins in the window
---@field scrollKey string|nil  guide and step it belongs to
---@field listHeight number  of the step list, smaller than set if the window gets too high
---@field isSmall boolean     paused: only the title is left, arrow and maps show nothing
---@field isOpenInside boolean|nil  the player wants to see it in this dungeon
local StepWindow = { isSmall = false }
ns.StepWindow = StepWindow

local READ_SECONDS = 0.25
-- The steps ahead rarely change by themselves, so without other news they are read less often.
local READS_PER_LIST = 4
-- Name of the guide, below it the way through its steps.
local TITLE_HEIGHT, TOOLS_HEIGHT = 34, 28
local HEADER = TITLE_HEIGHT + TOOLS_HEIGHT
local PADDING, GAP, LINE_GAP = 14, 6, 7
-- Columns: sign, text, box to tick off.
local ICON, BOX, BUTTON = 14, 14, 22
local TEXT_LEFT, BOX_ROOM = PADDING + ICON + 9, BOX + 10
local PLACE_HEIGHT, PLACE_LINE, FOOTER = 38, 19, 26
local TIMER_HEIGHT, TIMER_LINE = 26, 2
local ORIGIN_HEIGHT = 22
local SMALL_TOP, META_HEIGHT = 5, 22
-- More steps than this at once were skipped, not finished.
local FINISHED_AT_ONCE = 3
-- Sign after the guide's name: it opens a menu.
local PICK_ICON, PICK_ROOM = 9, 16
local HEAD_BUTTONS = 3
local MAX_RULES = 3
-- With a limited height: what is left at least of the current step and of the list.
local BODY_MIN, LIST_MIN = 60, 80
local WHEEL_STEP = 30

---@param frame Frame|table
---@param icon string
---@param tip string
---@param onClick fun()
---@return Button|table
local function headerButton(frame, icon, tip, onClick)
    return Theme.GlyphButton(frame, BUTTON, icon, onClick, function(tooltip) tooltip:SetText(tip) end, Theme.guide)
end

---@param direction 1|-1
local function goToStep(direction)
    local ref = Sources.GetActive()
    local source = ref and Sources.Get(ref.sourceId)
    if source then
        ns.Trip.NoteLeaving()
        source.GoToStep(direction)
        StepWindow.Read()
    end
end

---@return boolean
local function isInDungeon()
    local isIn, kind = IsInInstance()
    return isIn and (kind == "party" or kind == "raid") or false
end

--- Whether only the title is to be seen. In a dungeon that is a matter of its own, so outside
--- the window is as the player left it.
---@return boolean
local function wantsSmall()
    if not Settings.Get("tracker") then
        return false
    end
    if not isInDungeon() then
        StepWindow.isOpenInside = nil
    elseif Settings.Get("trackerDungeon") then
        return not StepWindow.isOpenInside
    end
    return GuideFusionDB.isTrackerSmall == true
end

---@param isSmall boolean
function StepWindow.SetSmall(isSmall)
    if Settings.Get("trackerDungeon") and isInDungeon() then
        StepWindow.isOpenInside = not isSmall
    else
        GuideFusionDB.isTrackerSmall = isSmall or nil
    end
    ns.Tip:Hide()
    StepWindow.Read()
    StepWindow.TidyUp()
    ns.GroupWindow.Read()
end

local WASH_ALPHA = 0.35 -- strips let the window shine through

function StepWindow.Create()
    StepWindow.wait, StepWindow.origin = nil, nil
    local frame = CreateFrame("Frame", "GuideFusionSteps", UIParent, "BackdropTemplate")
    frame:SetFrameStrata("MEDIUM")
    Theme.Panel(frame, Theme.guide.background)
    StepWindow.frame, StepWindow.rows, StepWindow.bars = frame, {}, {}
    -- The edge the stored place counts from; the setting takes over once a guide fills the window.
    local place = GuideFusionDB.floating and GuideFusionDB.floating.tracker
    frame.growsDown, frame.growsUp = true, not place or place[1] == "BOTTOMLEFT"
    frame:SetSize(Settings.Get("trackerWidth"), HEADER)
    Floating.Attach(frame, "tracker", { "BOTTOMRIGHT", -60, 200 })
    frame:SetScript("OnMouseUp", function(_, button) StepWindow.OnMouseUp(button) end)

    frame.facets = Theme.Facets(frame, HEADER + 30, 0.4, Theme.guide)
    frame.facets:SetPoint("TOPLEFT", 1, -1)
    frame.facets:SetPoint("TOPRIGHT", -1, -1)
    frame.open = headerButton(frame, "sidebar", L.OPEN_WINDOW, function() ns.MainWindow:OpenStart() end)
    frame.small = Theme.GlyphButton(frame, BUTTON, "pause", function() StepWindow.SetSmall(not StepWindow.isSmall) end, function(tooltip)
        tooltip:SetText(StepWindow.isSmall and L.RESUME_GUIDE or L.PAUSE_GUIDE)
        if not StepWindow.isSmall then
            tooltip:AddLine(L.PAUSE_GUIDE_HINT)
        end
    end, Theme.guide)
    frame.open:SetPoint("TOPRIGHT", -PADDING + 6, -(TITLE_HEIGHT - BUTTON) / 2)
    frame.view = headerButton(frame, "more", L.MENU, function() StepWindow.ShowMenu() end)
    frame.view:SetPoint("RIGHT", frame.open, "LEFT", 0, 0)
    frame.small:SetPoint("RIGHT", frame.view, "LEFT", 0, 0)
    frame.pick = CreateFrame("Button", nil, frame)
    frame.pick:SetPoint("TOPLEFT", 1, -1)
    frame.pick:SetPoint("BOTTOMRIGHT", frame, "TOPRIGHT", -PADDING - BUTTON * HEAD_BUTTONS, -TITLE_HEIGHT)
    frame.name = Theme.Text(frame, "body", Theme.guide.bright)
    frame.badge = Theme.Badge(frame, Theme.guide)
    frame.badge:SetPoint("LEFT", frame, "TOPLEFT", PADDING, -TITLE_HEIGHT / 2)
    frame.underline = Theme.Texture(frame, "OVERLAY", nil, Theme.guide.accent)
    frame.underline:SetHeight(2)
    frame.underline:SetPoint("BOTTOMLEFT", frame, "TOPLEFT", PADDING, -TITLE_HEIGHT - 1)
    frame.pick.icon = Theme.Texture(frame, "ARTWORK", Theme.Media("collapse"), Theme.guide.muted)
    frame.pick.icon:SetSize(PICK_ICON, PICK_ICON)
    frame.pick.icon:SetPoint("LEFT", frame.name, "RIGHT", PICK_ROOM - PICK_ICON, 0)
    frame.pick:SetScript("OnClick", function()
        if StepWindow.isSmall then
            StepWindow.SetSmall(false)
        else
            ns.GuideMenu.Show()
        end
    end)
    frame.pick:SetScript("OnMouseUp", function(_, button) StepWindow.OnMouseUp(button) end)
    frame.pick:SetScript("OnEnter", function()
        frame.pick.icon:SetVertexColor(unpack(Theme.guide.accent))
        ns.Tip:SetOwner(frame.pick, "ANCHOR_TOP")
        ns.Tip:SetText(StepWindow.isSmall and L.RESUME_GUIDE or L.SWITCH_GUIDE)
        ns.Tip:Show()
    end)
    frame.pick:SetScript("OnLeave", function()
        frame.pick.icon:SetVertexColor(unpack(Theme.guide.muted))
        ns.Tip:Hide()
    end)
    Floating.Forward(frame.pick, frame)

    local middle = -TITLE_HEIGHT - TOOLS_HEIGHT / 2
    frame.back = headerButton(frame, "back", L.STEP_BACK, function() goToStep(-1) end)
    frame.back:SetPoint("LEFT", frame, "TOPLEFT", PADDING - 6, middle)
    frame.count = Theme.Text(frame, "note", Theme.guide.text)
    frame.count:SetPoint("LEFT", frame.back, "RIGHT", 4, 0)
    frame.next = headerButton(frame, "expand", L.STEP_NEXT, function() goToStep(1) end)
    frame.next:SetPoint("LEFT", frame.count, "RIGHT", 4, 0)
    frame.place = headerButton(frame, "pin", L.SERVICES, function() ns.TargetMenu.Show() end)
    frame.place:SetPoint("RIGHT", frame, "TOPRIGHT", -PADDING + 6, middle)
    frame.map = headerButton(frame, "chart", L.STEP_ON_MAP, function()
        local _, step = Sources.GetActive()
        if step then
            ns.MainWindow:ShowStep(step)
        end
    end)
    frame.map:SetPoint("RIGHT", frame.place, "LEFT", 0, 0)
    ns.GuideTabs.Create(frame)

    -- What the current steps say. With a limited height it is scrolled between header and footer.
    -- Places in the content count from the upper edge of the window, like everywhere else.
    frame.body = CreateFrame("Frame", nil, frame)
    frame.body:SetClipsChildren(true)
    frame.body:SetScript("OnMouseWheel", function(_, delta) StepWindow.ScrollTo(StepWindow.scroll - delta * WHEEL_STEP) end)
    local content = CreateFrame("Frame", nil, frame.body)
    frame.content = content
    StepWindow.scroll, StepWindow.range = 0, 0
    StepWindow.scrollBar = ns.ScrollBar.New(frame.body, function(share) StepWindow.ScrollTo(share * StepWindow.range) end, Theme.guide)
    frame.side = ns.SideBox.New(frame)
    frame.headRule, frame.footRule = Theme.Rule(frame, Theme.guide), Theme.Rule(frame, Theme.guide)
    ---@type (Texture|table)[]
    frame.rules = {}
    for i = 1, MAX_RULES do
        frame.rules[i] = Theme.Rule(content, Theme.guide)
    end
    frame.placeIcon = Theme.Texture(content, "ARTWORK", Theme.Media("pin"), Theme.guide.accent)
    frame.placeIcon:SetSize(ICON + 2, ICON + 2)
    frame.placeName = Theme.Text(content, "place", Theme.guide.bright)
    frame.placeNote = Theme.Text(content, "small", Theme.guide.muted)
    frame.meta = Theme.Text(frame, "small", Theme.guide.muted)
    frame.ruler = Theme.Text(frame, "body", Theme.guide.text)
    frame.ruler:Hide()
    frame.border = Theme.Border(frame, Theme.guide)
    frame.bar = Theme.Bar(frame, 100, 3, Theme.guide)
    frame.share = Theme.Text(frame, "small", Theme.guide.text)
    StepWindow.list = ns.StepList.New(frame, function() StepWindow.ShowMenu() end)
    frame:Hide()

    local driver, clock, reads, isTidy = CreateFrame("Frame"), 0, 0, true
    driver:SetScript("OnUpdate", function(_, elapsed)
        clock = clock + elapsed
        if clock >= READ_SECONDS then
            clock, reads, isTidy = 0, (reads + 1) % READS_PER_LIST, false
            StepWindow.Read(reads > 0)
        elseif not isTidy and clock >= READ_SECONDS / 3 then
            -- Again and again, because RestedXP builds some of its frames late. In a frame of its
            -- own, like the reading of the action bar, so no single frame has to carry it all.
            isTidy = true
            StepWindow.TidyUp()
        end
    end)
    StepWindow.Refresh()
end

---@param button string
function StepWindow.OnMouseUp(button)
    if button == "RightButton" then
        StepWindow.ShowMenu()
    end
end

---@return GFMenuRow[]
local function viewRows()
    ---@type GFMenuRow[]
    local rows = {}
    for i, view in ipairs({ "full", "compact", "ultra" }) do
        rows[i] = {
            text = L["CHOICE_" .. view], color = view == Settings.Get("trackerView") and Theme.colors.accent or nil,
            onClick = function() Settings.Set("trackerView", view) end,
        }
    end
    return rows
end

--- Views and everything the smaller ones have no room for.
function StepWindow.ShowMenu()
    StepWindow.menu = StepWindow.menu or ns.Menu.New(UIParent)
    StepWindow.menu:Show({
        { text = L.STEP_NEXT, icon = "play", onClick = function() goToStep(1) end },
        { text = L.STEP_BACK, icon = "back", onClick = function() goToStep(-1) end },
        { isRule = true },
        { text = L.SWITCH_GUIDE, icon = "book", submenu = function() return ns.GuideMenu.Rows() end },
        { text = L.TABS, icon = "steps", submenu = ns.GuideTabs.Rows },
        { text = L.SERVICES, icon = "pin", submenu = ns.TargetMenu.Rows },
        { isRule = true },
        { text = L.VIEW, icon = "rows", submenu = viewRows },
        { text = StepWindow.isSmall and L.RESUME_GUIDE or L.PAUSE_GUIDE, icon = StepWindow.isSmall and "play" or "pause",
            onClick = function() StepWindow.SetSmall(not StepWindow.isSmall) end },
        { text = L.OPEN_WINDOW, icon = "sidebar", onClick = function() ns.MainWindow:OpenStart() end },
    })
end

---@param index number
---@return Button|table
function StepWindow.GetRow(index)
    local frame = StepWindow.frame
    local row = StepWindow.rows[index]
    if row then
        return row
    end
    row = CreateFrame("Button", nil, frame.content)
    row.wash = Theme.Texture(row, "BACKGROUND", Theme.Media("fade"), Theme.guide.hover)
    row.wash:SetAllPoints()
    row.wash:Hide()
    row.flash = Theme.Texture(row, "BACKGROUND", Theme.Media("fade"), Theme.guide.done)
    row.flash:SetAllPoints()
    row.flash:Hide()
    row.icon = Theme.Texture(row, "ARTWORK", nil, Theme.guide.muted)
    row.icon:SetSize(ICON, ICON)
    row.box = Theme.Texture(row, "ARTWORK", Theme.Media("box"), Theme.guide.muted)
    row.box:SetSize(BOX, BOX)
    row.text = Theme.Text(row, "body", Theme.guide.text)
    row.text:SetWordWrap(true)
    row.text:SetSpacing(2)
    row.count = Theme.Text(row, "note", Theme.guide.accent)
    row:SetScript("OnEnter", function()
        local action = row.tip or row.line and row.line.Toggle and (row.line.isDone and L.LINE_REOPEN or L.LINE_DONE)
        if action then
            ns.Motion.Light(row.wash, true)
            row.box:SetVertexColor(unpack(Theme.guide.accent))
        end
        if action or row.about then
            ns.Tip:SetOwner(row, "ANCHOR_LEFT")
            for i, text in ipairs(row.about or {}) do
                ns.Tip:AddLine(text, unpack(i > 1 and Theme.guide.text or Theme.guide.bright))
            end
            if action then
                ns.Tip:AddLine(action, unpack(row.about and Theme.guide.accent or Theme.guide.bright))
            end
            ns.Tip:Show()
        end
    end)
    row:SetScript("OnLeave", function()
        ns.Motion.Light(row.wash, false)
        row.box:SetVertexColor(unpack(not row.tip and row.line and row.line.isDone and Theme.guide.done or Theme.guide.muted))
        ns.Tip:Hide()
    end)
    row:SetScript("OnClick", function()
        if row.onClick then
            row.onClick()
        elseif row.line and row.line.Toggle then
            row.line.Toggle(not row.line.isDone)
        end
        StepWindow.Read()
    end)
    row:SetScript("OnMouseUp", function(_, button) StepWindow.OnMouseUp(button) end)
    -- Rows cover the window, so they have to let it be dragged.
    Floating.Forward(row, frame)
    StepWindow.rows[index] = row
    return row
end

---@type GFNode|nil
local shownRide

--- The flight or ship the way of the current step goes on with, unless the guide says so itself. The strip with
--- the time tells of a flight that is under way.
---@param state GFGuideState
---@return GFNode|nil
local function rideOf(state)
    if state.total == 0 or ns.Plain(UnitOnTaxi("player")) then
        shownRide = nil
        return nil
    end
    local ride = ns.Trip.Riding() or ns.Trip.NextRide()
    -- While the way is searched anew, the window must not jump.
    shownRide = ride or ns.Trip.IsSearching() and shownRide or nil
    for _, step in ipairs(shownRide and shownRide.mode == "fly" and state.steps or {}) do
        for _, line in ipairs(step.lines) do
            if line.sign and line.sign.mode == "fly" and not line.isDone then
                return nil
            end
        end
    end
    return shownRide
end

-- The quest log is read a moment after the login, and a quest just accepted takes a moment as well.
local MISSING_SECONDS = 3
---@type number|nil, number
local missingId, missingSince = nil, 0
---@type GFStrip|nil
local missingStrip

--- Notes a quest the current step needs and the character does not have. Kills do not count without it.
---@param state GFGuideState
local function readMissing(state)
    ---@type number|nil
    local found
    for _, step in ipairs(state.steps) do
        for _, line in ipairs(step.isMain and step.lines or {}) do
            if line.sign and line.sign.kind == "accept" and not line.isDone then
                missingId, missingStrip = nil, nil
                return -- the step says so itself
            elseif not found and line.questId and not line.isDone and not line.isInfo and ns.QuestData.IsMissing(line.questId) then
                found = line.questId
            end
        end
    end
    if found ~= missingId then
        missingId, missingSince, missingStrip = found, GetTime(), nil
    end
    local giver = found and GetTime() - missingSince >= MISSING_SECONDS and ns.QuestData.Start(found)
    if not (found and giver and giver.map) then
        missingStrip = nil
        return
    end
    local name = ns.QuestData.Name(found) or ""
    local text, target = L.QUEST_MISSING:format(name), ns.Trip.target
    local isLeading = target ~= nil and target.text == text
    missingStrip = {
        icon = "accept", text = text, action = isLeading and L.QUEST_MISSING_BACK or L.QUEST_MISSING_GO,
        hint = L.QUEST_MISSING_HINT:format(giver.name, ns.Geo.MapName(giver.map)),
        onClick = function()
            ns.Trip.SetTarget(not isLeading and ns.Geo.NewTarget(giver.map, giver.x / 100, giver.y / 100,
                L.QUEST_MISSING_ACCEPT:format(name, giver.name), text) or nil)
        end,
    }
end

--- What stands above the step: whom the player goes along with or waits for, which quest is missing, or who has the
--- shorter way.
---@return GFStrip|nil
local function stripOf()
    local text = not ns.Companion.name and ns.Wait.Text()
    if text then
        return { icon = "pause", text = text, action = L.WAIT_SKIP, hint = L.WAIT_HINT, onClick = ns.Wait.Skip }
    end
    return not ns.Companion.Member() and missingStrip or ns.Companion.Strip()
end

--- Everything visible as one text, to notice changes.
---@param state GFGuideState
---@param timers GFTimer[]
---@param ride GFNode|nil
---@return string
local function signatureOf(state, timers, ride)
    -- Levels taken from the quests are only known a while after the login.
    local ref = Sources.GetActive()
    local info = ref and ns.DungeonIndex.Get(ref)
    local low = tostring(info and info.low)
    local strip = stripOf()
    local parts = { state.name, tostring(state.step), tostring(state.total), low, state.problem or "", tostring(Settings.revision),
        ns.GuideTabs.Signature(), strip and strip.text .. strip.action or "", ns.Routes.OriginName(ref) or "",
        ride and ride.title .. (ride.from or "") or "" }
    for _, timer in ipairs(timers) do
        parts[#parts + 1] = "@" .. timer.text
    end
    for _, step in ipairs(state.steps) do
        parts[#parts + 1] = "#" .. tostring(step.index)
        for _, line in ipairs(step.lines) do
            parts[#parts + 1] = (line.isDone and "+" or "-") .. line.text
        end
    end
    for _, text in ipairs(state.following) do
        parts[#parts + 1] = text
    end
    return table.concat(parts, "\n")
end

--- Reads the guide addon and draws the window if something changed.
---@param isBrief boolean|nil  leaves out the steps ahead if the current one is still the same
function StepWindow.Read(isBrief)
    local frame = StepWindow.frame
    -- Also while the window is hidden, because the arrow and the route follow these colours.
    if Theme.UseGuide(ns.Routes.IsForeign(Sources.GetActive())) then
        StepWindow.signature = nil
        StepWindow.ApplyAlpha()
    end
    local isSmall = wantsSmall()
    if isSmall ~= StepWindow.isSmall then
        StepWindow.isSmall, StepWindow.signature = isSmall, nil
    end
    local isWanted = Settings.Get("tracker") and not (Settings.Get("trackerCombat") and InCombatLockdown())
    if not isWanted or #Sources.Available() == 0 then
        StepWindow.signature = nil
        frame:Hide()
        return
    end
    ns.Tabs.Sync()
    local ref = Sources.GetActive()
    local source = ref and Sources.Get(ref.sourceId)
    local view = Settings.Get("trackerView")
    local state = source and source.GetState(view == "compact" and Settings.Get("trackerNext") or 0) or {
        name = "GuideFusion", step = 0, total = 0, steps = {}, following = {},
        problem = L.NO_ACTIVE, Repair = function() ns.MainWindow:OpenStart() end,
    }
    readMissing(state)
    ---@type GFTimer[]
    local timers = {}
    for _, each in ipairs(Settings.Get("trackerTimers") and Sources.Available() or {}) do
        for _, timer in ipairs(each.GetTimers()) do
            timers[#timers + 1] = timer
        end
    end
    -- The guide addon does not know the time of every flight.
    local flight = Settings.Get("trackerTimers") and ns.Flights.Timer()
    if flight then
        for i = #timers, 1, -1 do
            if timers[i].text == flight.text then
                -- It knows the time to the second, but only begins once the character is in the air.
                flight = { text = flight.text, from = flight.from, till = timers[i].till }
                table.remove(timers, i)
            elseif timers[i].isFlight then
                table.remove(timers, i)
            end
        end
        flight.icon = "flight"
        table.insert(timers, 1, flight)
    end
    -- In company the own guide goes on unseen, with its sounds.
    local shown = ns.Companion.View(state)
    local ride = rideOf(shown)
    local signature = signatureOf(state, timers, ride) .. (shown ~= state and signatureOf(shown, timers, ride) or "")
    if signature ~= StepWindow.signature then
        isBrief = false
        StepWindow.signature = signature
        local isNewStep = StepWindow.PlayProgress(state)
        if isSmall then
            StepWindow.DrawSmall(state)
        else
            StepWindow.Draw(shown, timers, ride)
            StepWindow.ShowProgress(shown, isNewStep)
        end
        -- Only with a guide: the edge that is held then must not be that of an empty window.
        if state.total > 0 then
            Floating.SetGrowth(frame, Settings.Get("trackerGrow") == "growUp")
        end
    end
    if not isSmall then
        StepWindow.UpdateTimers(timers)
    end
    ns.GuideTabs.Place()
    frame.side:Place()
    if source and not isSmall and view == "full" and state.total > 0 then
        if not isBrief then
            StepWindow.list:Read(source, state.step, Settings.Get("trackerWidth") - 2, StepWindow.listHeight)
        end
    else
        StepWindow.list:Hide()
    end
    -- The smallest view has its menu beside the tabs.
    frame.view:SetShown(isSmall or view ~= "ultra")
    if not frame:IsShown() then
        frame:Show()
        ns.Motion.Fade(frame, 0, 1)
    end
end

--- Header with name, count and buttons; the smallest view has none.
---@param state GFGuideState
---@param isUltra boolean
function StepWindow.DrawHeader(state, isUltra)
    local frame = StepWindow.frame
    local hasSteps = state.total > 0
    local width = Settings.Get("trackerWidth")
    frame.count:SetText(hasSteps and ("%d / %d"):format(state.step, state.total) or "")
    for _, part in ipairs({ frame.facets, frame.name, frame.underline, frame.pick, frame.pick.icon, frame.open, frame.small }) do
        part:SetShown(not isUltra)
    end
    for _, part in ipairs({ frame.back, frame.count, frame.next, frame.map, frame.place }) do
        part:SetShown(hasSteps and not isUltra)
    end
    -- The sign follows the name directly, so the name is only as wide as it has to be.
    local room = width - PADDING * 2 - BUTTON * HEAD_BUTTONS - PICK_ROOM
    frame.underline:SetWidth(Theme.SetGuide(frame.name, frame.badge, state.name, room, Sources.GetActive() or nil) + PICK_ROOM)
    frame.badge:SetShown(frame.badge:IsShown() and not isUltra)
    local isSmall = StepWindow.isSmall
    frame.small.icon:SetTexture(Theme.Media(isSmall and "play" or "pause"))
    frame.facets:SetHeight(isSmall and TITLE_HEIGHT - 2 or HEADER + 30)
end

--- Paused: the title with its buttons, which stay where they are, whatever the view.
---@param state GFGuideState
function StepWindow.DrawSmall(state)
    local frame = StepWindow.frame
    frame:SetWidth(Settings.Get("trackerWidth"))
    StepWindow.DrawHeader(state, false)
    for _, part in ipairs({ frame.underline, frame.pick.icon, frame.back, frame.count, frame.next, frame.map,
        frame.place, frame.body, frame.headRule, frame.footRule, frame.meta, frame.bar, frame.share }) do
        part:Hide()
    end
    frame.side:Hide()
    StepWindow.PlaceOrigin(nil, 0)
    StepWindow.PlaceTimers({}, 0)
    if StepWindow.wait then
        StepWindow.wait:Hide()
    end
    frame:SetHeight(TITLE_HEIGHT)
    ns.GuideTabs.Draw(false, 1)
end

--- Where the player is needed now: the person to talk to, or else the zone.
---@param state GFGuideState
---@return string|nil name
---@return string note
local function placeOf(state)
    local zone = state.map and ns.Geo.MapName(state.map)
    ---@type GFSign|table|nil, string|nil
    local task, quest
    for _, step in ipairs(state.steps) do
        for _, line in ipairs(step.isMain and step.lines or {}) do
            local person = line.icon == "talk" and line.text:match("|c%x%x%x%x%x%x%x%x(.-)|r")
            if person and person ~= "" then
                return person, zone or ""
            end
            if line.sign and not task then
                task, quest = line.sign, line.quest
            elseif line.quest ~= quest and line.sign then
                quest = nil -- several quests, no single name
            end
        end
    end
    return zone, task and Theme.SignText(task) .. (quest and ": " .. quest or "") or ""
end

---@param state GFGuideState
---@param top number
---@return number top  below it
function StepWindow.DrawPlace(state, top)
    local frame = StepWindow.frame
    local name, note = placeOf(state)
    for _, part in ipairs({ frame.placeIcon, frame.placeName, frame.placeNote }) do
        part:SetShown(name ~= nil)
    end
    if not name then
        return top
    end
    local scale = Theme.StepTextScale()
    Theme.StyleText(frame.placeName, "place", Theme.guide.bright, scale)
    Theme.StyleText(frame.placeNote, "small", Theme.guide.muted, scale)
    frame.placeIcon:SetPoint("TOPLEFT", PADDING - 1, -top - 3 - PLACE_LINE * (scale - 1) / 2)
    frame.placeName:SetPoint("TOPLEFT", TEXT_LEFT, -top)
    frame.placeName:SetWidth(Settings.Get("trackerWidth") - TEXT_LEFT - PADDING)
    frame.placeName:SetText(name)
    frame.placeNote:SetPoint("TOPLEFT", TEXT_LEFT, -top - PLACE_LINE * scale)
    frame.placeNote:SetWidth(Settings.Get("trackerWidth") - TEXT_LEFT - PADDING)
    frame.placeNote:SetText(note)
    return top + (note ~= "" and PLACE_HEIGHT or PLACE_HEIGHT - 14) * scale
end

--- How far the guide is, at the lower end; in the smallest view only a line.
---@param state GFGuideState
---@param isUltra boolean
function StepWindow.DrawProgress(state, isUltra)
    local frame, width = StepWindow.frame, Settings.Get("trackerWidth")
    local share = math.min(1, state.step / math.max(1, state.total))
    frame.bar:SetShown(state.total > 0)
    frame.share:SetShown(state.total > 0 and not isUltra)
    frame.bar:ClearAllPoints()
    if isUltra then
        frame.bar:SetSize(width - 2, 2)
        frame.bar:SetPoint("BOTTOMLEFT", 1, 1)
    else
        frame.share:SetText(("%d %%"):format(share * 100))
        frame.share:SetPoint("RIGHT", frame, "BOTTOMRIGHT", -PADDING, FOOTER / 2)
        frame.bar:SetSize(width - PADDING * 2 - 44, 3)
        frame.bar:SetPoint("LEFT", frame, "BOTTOMLEFT", PADDING, FOOTER / 2)
    end
    frame.bar:SetShare(share)
end

--- What the smallest view shows: the first task of the current step to tick off, and what the guide says about it.
--- What runs alongside is only counted, or else it would take the place of a step without tasks.
---@param state GFGuideState
---@return GFActiveStep|nil step
---@return GFStepLine|nil task    without one there is only the text
---@return GFStepLine|nil advice  what to do for it
---@return number more            other open tasks
local function firstTask(state)
    ---@type GFActiveStep|nil, GFStepLine|nil, GFStepLine|nil
    local found, task, advice
    ---@type GFActiveStep|nil, GFStepLine|nil
    local spareStep, spare
    local open = 0
    for _, step in ipairs(state.steps) do
        ---@type GFStepLine|nil
        local said
        for _, line in ipairs(step.lines) do
            if line.Toggle and not line.isDone then
                open = open + 1
                if step.isMain and not task then
                    found, task, advice = step, line, said
                end
            elseif not line.Toggle and not line.isHint and not line.foes then
                said = line
            end
            -- Better the text of a step without tasks than one that is ticked off.
            if step.isMain and (not spare or spare.isHint and not line.isHint
                or spare.Toggle and not line.Toggle and not line.isHint) then
                spareStep, spare = step, line
            end
        end
    end
    if not task then
        return spareStep, nil, spare, open
    end
    return found, task, advice, open - 1
end

--- Everything the given steps say, for a tooltip.
---@param title string
---@param steps GFActiveStep[]
---@return string[]
local function wholeSteps(title, steps)
    local texts = { title }
    ---@type string|nil
    local quest
    for i, step in ipairs(steps) do
        if not step.isMain and i > 1 and steps[i - 1].isMain then
            texts[#texts + 1] = Theme.InColor(L.ALONGSIDE, Theme.guide.accent)
        end
        for _, line in ipairs(step.lines) do
            local text = Theme.WithoutColors(line.text)
            if line.quest and line.quest ~= quest then
                quest = line.quest
                texts[#texts + 1] = Theme.InColor(quest, Theme.guide.accent)
            end
            texts[#texts + 1] = line.isDone and line.Toggle and Theme.InColor(text, Theme.guide.done)
                or line.isHint and Theme.InColor(text, Theme.guide.hint) or text
        end
    end
    return texts
end

--- The smallest view: what to do and how far it is.
---@param add fun(text: string, role: GFTextRole, color: GFColor, icon: string|nil, iconColor: GFColor|nil, box: string|nil): table
---@param state GFGuideState
---@return number more  other open tasks
function StepWindow.DrawTask(add, state)
    local step, task, advice, more = firstTask(state)
    ---@type table[]
    local rows = {}
    if step and advice then
        rows[1] = StepWindow.AddLine(add, step, advice)
        if not task and not state.isCompany then
            -- Nothing to tick off: the sign at its end leads on to the next step.
            rows[1].onClick, rows[1].tip = function() goToStep(1) end, L.STEP_FINISH
            rows[1].box:SetTexture(Theme.Media("expand"))
            rows[1].box:SetVertexColor(unpack(Theme.guide.muted))
            rows[1].box:Show()
        end
    end
    if step and task then
        rows[#rows + 1] = StepWindow.AddLine(add, step, task)
    end
    local about = wholeSteps(state.total > 0 and L.STEP_OF:format(state.step, state.total) or state.name, state.steps)
    for _, row in ipairs(rows) do
        row.about = about
    end
    return more
end

--- Last line of the smallest view: where in guide and world this belongs.
---@param state GFGuideState
---@param more number  other open tasks
---@param top number
---@return number top  below it
function StepWindow.DrawMeta(state, more, top)
    local frame = StepWindow.frame
    local hasSteps = state.total > 0
    if not hasSteps then
        return top
    end
    local zone = state.map and ns.Geo.MapName(state.map)
    ---@type string[]
    local parts = { ("%d / %d"):format(state.step, state.total) }
    parts[#parts + 1] = more > 0 and Theme.InColor(L.MORE_OPEN:format(more), Theme.guide.accent) or nil
    parts[#parts + 1] = zone
    Theme.StyleText(frame.meta, "small", Theme.guide.muted, Theme.StepTextScale())
    frame.meta:SetText(table.concat(parts, "  ·  "))
    frame.meta:SetPoint("LEFT", frame, "TOPLEFT", TEXT_LEFT + 1, -top - META_HEIGHT / 2)
    frame.meta:SetWidth(Settings.Get("trackerWidth") - TEXT_LEFT - PADDING)
    return top + META_HEIGHT
end

---@param state GFGuideState
---@param timers GFTimer[]
---@param ride GFNode|nil  to take before anything else
function StepWindow.Draw(state, timers, ride)
    local frame, used, ruled = StepWindow.frame, 0, 0
    local width, view = Settings.Get("trackerWidth"), Settings.Get("trackerView")
    local isUltra, hasSteps = view == "ultra", state.total > 0
    local hasStrip = #timers > 0 or stripOf() ~= nil
    local top = isUltra and (hasStrip and 1 or SMALL_TOP) or hasSteps and HEADER or TITLE_HEIGHT
    frame:SetWidth(width)
    StepWindow.DrawHeader(state, isUltra)
    frame.body:Show()

    ---@param line Texture|table
    local function place(line)
        line:SetSize(width - 2, 1)
        line:SetPoint("TOPLEFT", 1, -top)
        top = top + 1
    end

    --- Hairline across the window; what follows begins below it.
    local function rule()
        ruled = ruled + 1
        place(frame.rules[ruled])
    end

    local hasHead = not isUltra and (hasSteps or state.problem ~= nil)
    frame.headRule:SetShown(hasHead)
    if hasHead then
        place(frame.headRule)
    end
    top = StepWindow.PlaceOrigin(not isUltra and hasSteps and ns.Routes.OriginName(Sources.GetActive()) or nil, top)
    -- What runs right now comes first, as a strip from edge to edge.
    top = StepWindow.PlaceWait(StepWindow.PlaceTimers(timers, top))
    top = top + (isUltra and hasStrip and SMALL_TOP or 0)
    -- Where the next row goes.
    local home, more, scale = frame.content, 0, Theme.StepTextScale()

    ---@param text string
    ---@param role GFTextRole
    ---@param color GFColor
    ---@param icon string|nil  Media name, "" for its room without a sign
    ---@param iconColor GFColor|nil
    ---@param box "box"|"box-on"|nil  to tick off
    ---@param count string|nil  at the right; the text then has only one line
    ---@param isWrapped boolean|nil  or several all the same
    ---@return Button|table
    local function add(text, role, color, icon, iconColor, box, count, isWrapped)
        used = used + 1
        local row = StepWindow.GetRow(used)
        row.line, row.onClick, row.tip, row.about = nil, nil, nil, nil
        row.isSide = home ~= frame.content
        if row:GetParent() ~= home then
            row:SetParent(home)
        end
        Theme.StyleText(row.text, role, color, scale)
        -- Sign and box stand at the middle of the first line, whatever the size of the text.
        Theme.StyleText(frame.ruler, role, color, scale)
        frame.ruler:SetText("Ag")
        local lineHeight = frame.ruler:GetStringHeight()
        local firstLine = math.max(ICON, lineHeight)
        local middle = LINE_GAP / 2 + firstLine / 2
        local left = icon and TEXT_LEFT or PADDING
        row.text:ClearAllPoints()
        row.text:SetPoint("TOPLEFT", left, -middle + lineHeight / 2)
        row.count:SetShown(count ~= nil)
        if count then
            Theme.StyleText(row.count, role, Theme.guide.accent, scale)
            row.count:SetText(count)
            row.count:SetPoint("RIGHT", row, "TOPRIGHT", -PADDING - BOX_ROOM, -middle)
        end
        row.text:SetWordWrap(count == nil or isWrapped == true)
        row.text:SetWidth(width - left - PADDING - BOX_ROOM - (count and row.count:GetStringWidth() + GAP or 0))
        row.text:SetText(text)
        local hasIcon = icon ~= nil and icon ~= ""
        row.icon:SetShown(hasIcon)
        if hasIcon then
            row.icon:SetTexture(Theme.Media(icon))
            row.icon:SetVertexColor(unpack(iconColor or Theme.guide.muted))
        end
        row.icon:SetPoint("CENTER", row, "TOPLEFT", PADDING + ICON / 2, -middle)
        row.box:SetShown(box ~= nil)
        row.box:SetPoint("CENTER", row, "TOPRIGHT", -PADDING - BOX / 2, -middle)
        if box then
            row.box:SetTexture(Theme.Media(box))
            row.box:SetVertexColor(unpack(box == "box-on" and Theme.guide.done or Theme.guide.muted))
        end
        local height = math.ceil(row.text:GetStringHeight() + firstLine - lineHeight) + LINE_GAP
        row:ClearAllPoints()
        row.top = top
        row:SetPoint("TOPLEFT", 1, -top)
        row:SetSize(width - 2, height)
        row:Show()
        top = top + height
        return row
    end

    -- What runs alongside has a window of its own.
    local bodyTop, side = top, frame.side
    home, top = side.frame, side.ABOVE
    local alongside = not isUltra and StepWindow.AddAlongside(add, state) or {}
    if #alongside > 0 then
        side:Show(width, top, alongside)
    else
        side:Hide()
    end
    home, top = frame.content, bodyTop

    if state.problem then
        top = top + (isUltra and 0 or GAP)
        local row = add(state.problem, "body", Theme.kinds.accept, "compass", Theme.kinds.accept)
        row.onClick = state.Repair
        top = top + (isUltra and 0 or GAP)
    end
    frame.meta:SetShown(isUltra and hasSteps)
    if isUltra then
        for _, part in ipairs({ frame.placeIcon, frame.placeName, frame.placeNote }) do
            part:Hide()
        end
        if ride then
            add(ride.title, "body", Theme.guide.bright, Theme.SignName(ride), Theme.modes[ride.mode])
        end
        more = StepWindow.DrawTask(add, state)
    else
        if hasSteps then
            if state.problem then
                rule()
            end
            if ride then
                top = top + GAP
                add(ride.title, "body", Theme.guide.bright, Theme.SignName(ride), Theme.modes[ride.mode])
                if ride.from then
                    add(L.FLIGHT_FROM:format(ride.from), "small", Theme.guide.muted, "")
                end
                top = top + GAP
                rule()
            end
            top = StepWindow.DrawPlace(state, top + PADDING - 2)
        else
            StepWindow.DrawPlace(state, top)
        end
        StepWindow.AddCurrent(add, state, view == "compact")
        top = top + (hasSteps and GAP or 0)
        if #state.following > 0 then
            rule()
            top = top + GAP
            add(L.COMING_UP, "small", Theme.guide.muted)
            for _, text in ipairs(state.following) do
                add(Theme.WithoutColors(text), "note", Theme.guide.text, "dot-small")
            end
            top = top + GAP / 2
        end
    end
    for i = used + 1, #StepWindow.rows do
        StepWindow.rows[i]:Hide()
    end
    for i, line in ipairs(frame.rules) do
        line:SetShown(i <= ruled)
    end

    -- Everything below the body keeps its place; if it gets too high the list gives way first.
    local below = isUltra and SMALL_TOP + (hasSteps and META_HEIGHT or 0) or hasSteps and FOOTER + 1 or 0
    local list, body = view == "full" and hasSteps and Settings.Get("trackerList") or 0, top - bodyTop
    if Settings.Get("trackerLimit") then
        local over = math.max(0, top + list + below - Settings.Get("trackerMax"))
        local less = math.min(over, math.max(0, list - LIST_MIN))
        list = list - less
        body = math.max(math.min(BODY_MIN, body), body - (over - less))
    end
    StepWindow.listHeight = list
    StepWindow.PlaceBody(state, bodyTop, body, top - bodyTop)

    top = bodyTop + body
    if isUltra then
        top = StepWindow.DrawMeta(state, more, top) + SMALL_TOP
    elseif hasSteps then
        StepWindow.list.frame:SetPoint("TOPLEFT", 1, -top)
        top = top + list
        place(frame.footRule)
        top = top + FOOTER
    end
    frame.footRule:SetShown(hasSteps and not isUltra)
    StepWindow.DrawProgress(state, isUltra)
    frame:SetHeight(top)
    ns.GuideTabs.Draw(true, Settings.Get("trackerAlpha") / 100, isUltra)
end

--- Cuts what the steps say to the given height. A new step is shown from its beginning.
---@param state GFGuideState
---@param top number
---@param height number   in sight
---@param content number  height of everything
function StepWindow.PlaceBody(state, top, height, content)
    local frame = StepWindow.frame
    local key = state.name .. "\n" .. state.step
    local offset = key == StepWindow.scrollKey and StepWindow.scroll or 0
    StepWindow.scrollKey, StepWindow.bodyTop = key, top
    StepWindow.range = math.max(0, content - height)
    frame.body:SetPoint("TOPLEFT", 0, -top)
    frame.body:SetSize(Settings.Get("trackerWidth"), math.max(1, height))
    frame.content:SetSize(Settings.Get("trackerWidth"), math.max(1, top + content))
    -- Without anything to scroll the wheel stays with the game.
    frame.body:EnableMouseWheel(StepWindow.range > 0)
    StepWindow.ScrollTo(offset)
end

---@param offset number
function StepWindow.ScrollTo(offset)
    local frame = StepWindow.frame
    offset = math.max(0, math.min(StepWindow.range, offset))
    StepWindow.scroll = offset
    local height = frame.body:GetHeight()
    frame.content:SetPoint("TOPLEFT", 0, StepWindow.bodyTop + offset)
    StepWindow.scrollBar:Place(0, height, height + StepWindow.range, offset)
    -- What is cut off must not take clicks meant for header and footer.
    local first = StepWindow.bodyTop + offset
    for _, row in ipairs(StepWindow.rows) do
        if row:IsShown() then
            local above = row.isSide and 0 or math.max(0, first - row.top)
            local under = row.isSide and 0 or math.max(0, row.top + row:GetHeight() - first - height)
            local isInSight = above + under < row:GetHeight()
            row:EnableMouse(isInSight)
            row:SetHitRectInsets(0, 0, isInSight and above or 0, isInSight and under or 0)
        end
    end
end

---@param line GFStepLine
---@return boolean
local function isWantedLine(line)
    return not line.isDone or Settings.Get("trackerDone")
end

--- Lets counts like "3/8" stand out, in green once they are full.
---@param text string
---@return string
local function withCounts(text)
    if text:find("|T", 1, true) then
        return text -- numbers of a picture
    end
    return (text:gsub("%f[%d](%d+)/(%d+)%f[%D]", function(done, wanted)
        return Theme.InColor(done .. "/" .. wanted, done == wanted and Theme.guide.done or Theme.guide.accent)
    end))
end

--- "Claws: 2/8" or "2/8 Claws" in two parts.
---@param text string
---@return string name
---@return string count  empty without
local function splitCount(text)
    local name, count = text:match("^(.-)%s*:?%s*(%d+/%d+)%s*$")
    if not name or name == "" then
        count, name = text:match("^%s*(%d+/%d+)%s+(.+)$")
    end
    return name or text, count or ""
end

-- Three dots behind a task: the tooltip has advice for it.
local MORE_MARK = "  " .. Theme.InlineMedia("more", Theme.colors.hint)

--- A task of the current step, with its count at the right.
---@param add fun(text: string, role: GFTextRole, color: GFColor, icon: string|nil, iconColor: GFColor|nil, box: string|nil, count: string|nil, isWrapped: boolean|nil): table
---@param step GFActiveStep
---@param line GFStepLine
---@param mark string  after the text
---@return Button|table row
function StepWindow.AddTask(add, step, line, mark)
    local name, count = splitCount(Theme.WithoutColors(line.text))
    if count == "" or line.text:find("|T", 1, true) then
        return StepWindow.AddLine(add, step, line, mark)
    end
    local row = add(name .. mark, "body", line.isDone and Theme.guide.muted or Theme.guide.bright, nil, nil,
        line.isDone and "box-on" or "box", count, true)
    row.count:SetTextColor(unpack(line.isDone and Theme.guide.done or Theme.guide.accent))
    row.line = line
    return row
end

--- The current step: the tasks before what the guide says about them. A sentence that only repeats them is left at the
--- enemies it names. The compact view has advice only in the tooltip as long as there is something to do.
---@param add fun(text: string, role: GFTextRole, color: GFColor, icon: string|nil, iconColor: GFColor|nil, box: string|nil, count: string|nil, isWrapped: boolean|nil): table
---@param state GFGuideState
---@param isCompact boolean
function StepWindow.AddCurrent(add, state, isCompact)
    for _, step in ipairs(state.steps) do
        local lines = step.isMain and step.lines or {}
        local lastTask, hasOpen, hasAdvice, isCut = 0, false, false, false
        for i, line in ipairs(lines) do
            lastTask = line.Toggle and i or lastTask
            hasOpen = hasOpen or line.Toggle ~= nil and not line.isDone
            hasAdvice = hasAdvice or line.isHint == true and not line.Toggle
            isCut = isCut or line.foes ~= nil
        end
        local hidesAdvice = isCompact and hasOpen and hasAdvice
        local about = (isCut or hidesAdvice) and wholeSteps(L.STEP_OF:format(state.step, state.total), { step }) or nil
        local mark = hidesAdvice and MORE_MARK or ""
        ---@type GFStepLine[]
        local later = {}
        -- Below tasks without a sign it begins where they do.
        ---@type string|nil
        local edge
        local function flush()
            for _, line in ipairs(later) do
                if line.foes then
                    add(line.foes, "note", Theme.guide.muted, edge).about = about
                else
                    add(Theme.WithoutColors(line.text), "note", Theme.guide.hint, edge).line = line
                end
            end
            later = {}
        end
        -- Advice right below a task belongs to that one.
        local isBelow = false
        for i, line in ipairs(lines) do
            local isAdvice = line.isHint and not line.Toggle
            if line.Toggle then
                isBelow = true
                if isWantedLine(line) then
                    local row = StepWindow.AddTask(add, step, line, line.isDone and "" or mark)
                    row.about, edge = about, not row.count:IsShown() and "" or nil
                    mark = line.isDone and mark or ""
                end
            else
                if isBelow then
                    flush()
                end
                isBelow = isBelow and isAdvice == true
                if line.foes or isAdvice and i < lastTask and not isBelow then
                    if line.foes ~= "" and not (isAdvice and hidesAdvice) then
                        later[#later + 1] = line
                    end
                elseif isWantedLine(line) and not (isAdvice and hidesAdvice) then
                    StepWindow.AddLine(add, step, line)
                end
            end
        end
        flush()
    end
end

--- What runs alongside the current step: a line for each open task. What the guide says about them is in their
--- tooltips, because it mostly says the same in more words. Only a step without tasks shows its text.
---@param add fun(text: string, role: GFTextRole, color: GFColor, icon: string|nil, iconColor: GFColor|nil, box: string|nil, count: string|nil): table
---@param state GFGuideState
---@return string[] open
function StepWindow.AddAlongside(add, state)
    ---@type string[]
    local open = {}
    local isClosed = ns.SideBox.IsClosed()
    for _, step in ipairs(state.steps) do
        local hasTasks = false
        for _, line in ipairs(step.lines) do
            hasTasks = hasTasks or line.Toggle ~= nil
        end
        for _, line in ipairs(step.isMain and {} or step.lines) do
            if not line.isDone and (line.Toggle or not hasTasks) then
                local text = Theme.WithoutColors(line.text)
                open[#open + 1] = text
                if not isClosed and line.Toggle then
                    local name, count = splitCount(text)
                    local row = add(name, "note", Theme.guide.text, nil, nil, "box", count)
                    row.line, row.about = line, wholeSteps(L.ALONGSIDE, { step })
                elseif not isClosed then
                    add(withCounts(line.text), "note", line.isHint and Theme.guide.hint or Theme.guide.text).line = line
                end
            end
        end
    end
    return open
end

---@type { name: string, step: number, total: number, done: number, open: GFNodeKind|nil }|nil
local progress
---@type table<string, boolean>  tasks to tick off, and whether they were done
local finished = {}

--- The guide was closed, which is no progress in the one that comes after it.
function StepWindow.ForgetProgress()
    progress, finished = nil, {}
end

--- A sound for whatever was finished, but not for jumping around in the guide.
---@param state GFGuideState
---@return boolean isNewStep
function StepWindow.PlayProgress(state)
    local done = 0
    ---@type GFNodeKind|nil  what the first open task asks for
    local open
    for _, step in ipairs(state.steps) do
        for _, line in ipairs(step.isMain and step.lines or {}) do
            done = done + (line.isDone and line.Toggle and 1 or 0)
            if not line.isDone and not line.isHint then
                open = open or line.sign and line.sign.kind
            end
        end
    end
    local last = progress
    progress = { name = state.name, step = state.step, total = state.total, done = done, open = open }
    if not last then
        return false
    elseif last.name ~= state.name then
        -- The guide addon goes on to the next guide by itself after the last step.
        if last.total > 1 and last.step >= last.total - 1 then
            Settings.PlaySound("finished")
        end
        return true
    end
    -- Quests have their own sounds, everything else shares those of tasks and steps.
    local quest = (last.open == "accept" or last.open == "turnin") and last.open or nil
    local ahead = state.step - last.step
    if ahead > 0 and ahead <= FINISHED_AT_ONCE then
        Settings.PlaySound(quest or "step")
    elseif ahead < 0 and -ahead <= FINISHED_AT_ONCE or ahead == 0 and done < last.done then
        Settings.PlaySound("back")
    elseif ahead == 0 and done > last.done then
        Settings.PlaySound(quest or "task")
    end
    return ahead ~= 0
end

--- Lights up what was just finished, and lets a new step appear softly.
---@param state GFGuideState
---@param isNewStep boolean
function StepWindow.ShowProgress(state, isNewStep)
    ---@type table<string, boolean>
    local seen = {}
    for _, row in ipairs(StepWindow.rows) do
        local line = row:IsShown() and row.line
        if isNewStep then
            ns.Motion.Fade(row, 0, 1, ns.Motion.GROW)
        end
        if line and line.Toggle then
            local key, isDone = state.name .. state.step .. Theme.WithoutColors(line.text):gsub("%d+", "#"), line.isDone == true
            seen[key] = isDone
            if isDone and finished[key] == false then
                ns.Motion.Flash(row.flash, 0.4)
                ns.Motion.Run(row.box, ns.Motion.GLIDE, function(share)
                    row.box:SetSize(BOX * (0.5 + share / 2), BOX * (0.5 + share / 2))
                end)
            end
        end
    end
    finished = seen
end

---@param index number
---@return Frame|table
function StepWindow.GetBar(index)
    local bar = StepWindow.bars[index]
    if not bar then
        bar = CreateFrame("Frame", nil, StepWindow.frame)
        bar:SetHeight(TIMER_HEIGHT)
        bar.wash = Theme.Texture(bar, "BACKGROUND", nil, Theme.guide.accent)
        bar.wash:SetAllPoints()
        bar.ground = Theme.Texture(bar, "BORDER", nil, Theme.guide.track)
        bar.ground:SetPoint("BOTTOMLEFT")
        bar.ground:SetPoint("BOTTOMRIGHT")
        bar.ground:SetHeight(TIMER_LINE)
        bar.fill = Theme.Texture(bar, "ARTWORK", nil, Theme.guide.accent)
        bar.fill:SetPoint("BOTTOMLEFT")
        bar.fill:SetHeight(TIMER_LINE)
        bar.icon = Theme.Texture(bar, "ARTWORK", nil, Theme.guide.accent)
        bar.icon:SetSize(ICON, ICON)
        bar.icon:SetPoint("CENTER", bar, "LEFT", PADDING + ICON / 2, TIMER_LINE / 2)
        bar.rest = Theme.Text(bar, "note", Theme.guide.bright)
        bar.rest:SetPoint("RIGHT", -PADDING, TIMER_LINE / 2)
        bar.text = Theme.Text(bar, "note", Theme.guide.text)
        bar.text:SetPoint("LEFT", TEXT_LEFT, TIMER_LINE / 2)
        bar.text:SetPoint("RIGHT", bar.rest, "LEFT", -GAP, 0)
        StepWindow.bars[index] = bar
    end
    return bar
end

---@param timers GFTimer[]
---@param top number
---@return number top  below the bars
function StepWindow.PlaceTimers(timers, top)
    for i, timer in ipairs(timers) do
        local bar = StepWindow.GetBar(i)
        bar:SetWidth(Settings.Get("trackerWidth") - 2)
        bar:ClearAllPoints()
        bar:SetPoint("TOPLEFT", 1, -top)
        bar.icon:SetTexture(Theme.Media(timer.icon or "play"))
        -- A flight has the colour of its sign and its line on the maps.
        local color = timer.icon == "flight" and Theme.modes.fly or Theme.guide.accent
        bar.wash:SetVertexColor(color[1], color[2], color[3], WASH_ALPHA)
        bar.fill:SetVertexColor(unpack(color))
        bar.icon:SetVertexColor(unpack(color))
        bar.text:SetText(timer.text)
        bar:Show()
        top = top + TIMER_HEIGHT
    end
    for i = #timers + 1, #StepWindow.bars do
        StepWindow.bars[i]:Hide()
    end
    return top
end

--- Strip that tells which addon the guide comes from.
---@param name string|nil  without, there is none
---@param top number
---@return number top  below it
function StepWindow.PlaceOrigin(name, top)
    local strip = StepWindow.origin
    if not name then
        if strip then
            strip:Hide()
        end
        return top
    end
    if not strip then
        strip = CreateFrame("Button", nil, StepWindow.frame)
        StepWindow.origin = strip
        strip:SetHeight(ORIGIN_HEIGHT)
        strip.ground = Theme.Texture(strip, "BACKGROUND", nil, Theme.guide.hover)
        strip.ground:SetAllPoints()
        strip.icon = Theme.Texture(strip, "ARTWORK", Theme.Media("book"), Theme.guide.accent)
        strip.icon:SetSize(ICON - 2, ICON - 2)
        strip.icon:SetPoint("CENTER", strip, "LEFT", PADDING + ICON / 2, 0)
        strip.text = Theme.Text(strip, "small", Theme.guide.accent)
        strip.text:SetPoint("LEFT", TEXT_LEFT, 0)
        strip.text:SetPoint("RIGHT", -PADDING, 0)
        strip.rule = Theme.Rule(strip, Theme.guide)
        strip.rule:SetPoint("BOTTOMLEFT")
        strip.rule:SetPoint("BOTTOMRIGHT")
        strip:SetScript("OnEnter", function()
            ns.Tip:SetOwner(strip, "ANCHOR_LEFT")
            ns.Tip:AddLine(L.ORIGIN:format(strip.name))
            ns.Tip:AddLine(L.ORIGIN_HINT:format(strip.name))
            ns.Tip:Show()
        end)
        strip:SetScript("OnLeave", function() ns.Tip:Hide() end)
        strip:SetScript("OnMouseUp", function(_, button) StepWindow.OnMouseUp(button) end)
        Floating.Forward(strip, StepWindow.frame)
    end
    strip.name = name
    strip.text:SetText(L.ORIGIN:format(name))
    strip:SetWidth(Settings.Get("trackerWidth") - 2)
    strip:ClearAllPoints()
    strip:SetPoint("TOPLEFT", 1, -top)
    strip:Show()
    return top + ORIGIN_HEIGHT
end

--- Strip about somebody of the group. A click does what stands at its end.
---@param top number
---@return number top  below it
function StepWindow.PlaceWait(top)
    local about = stripOf()
    local strip = StepWindow.wait
    if not about then
        if strip then
            strip:Hide()
        end
        return top
    end
    if not strip then
        strip = CreateFrame("Button", nil, StepWindow.frame)
        StepWindow.wait = strip
        strip:SetHeight(TIMER_HEIGHT)
        strip.ground = Theme.Texture(strip, "BACKGROUND", nil, Theme.guide.timer)
        strip.ground:SetAllPoints()
        strip.ground:SetAlpha(WASH_ALPHA)
        strip.wash = Theme.Texture(strip, "BORDER", Theme.Media("fade"), Theme.guide.hover)
        strip.wash:SetAllPoints()
        strip.wash:Hide()
        strip.icon = Theme.Texture(strip, "ARTWORK", Theme.Media("pause"), Theme.guide.hint)
        strip.icon:SetSize(ICON, ICON)
        strip.icon:SetPoint("CENTER", strip, "LEFT", PADDING + ICON / 2, 0)
        strip.skip = Theme.Text(strip, "note", Theme.guide.accent)
        strip.skip:SetPoint("RIGHT", -PADDING, 0)
        strip.text = Theme.Text(strip, "note", Theme.guide.hint)
        strip.text:SetPoint("LEFT", TEXT_LEFT, 0)
        strip.text:SetPoint("RIGHT", strip.skip, "LEFT", -GAP, 0)
        strip:SetScript("OnEnter", function()
            ns.Motion.Light(strip.wash, true)
            ns.Tip:SetOwner(strip, "ANCHOR_LEFT")
            ns.Tip:AddLine(strip.about.text, unpack(Theme.guide.bright))
            ns.Tip:AddLine(strip.about.hint, unpack(Theme.guide.text))
            ns.Tip:Show()
        end)
        strip:SetScript("OnLeave", function()
            ns.Motion.Light(strip.wash, false)
            ns.Tip:Hide()
        end)
        strip:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        strip:SetScript("OnClick", function(_, button)
            ns.Tip:Hide()
            local run = button == "RightButton" and strip.about.onDecline or strip.about.onClick
            run()
            Settings.PlaySound("switch")
            StepWindow.Read()
        end)
        Floating.Forward(strip, StepWindow.frame)
    end
    strip.about = about
    strip.icon:SetTexture(Theme.Media(about.icon))
    strip.skip:SetText(about.action)
    strip.text:SetText(about.text)
    strip:SetWidth(Settings.Get("trackerWidth") - 2)
    strip:ClearAllPoints()
    strip:SetPoint("TOPLEFT", 1, -top)
    strip:Show()
    return top + TIMER_HEIGHT
end

---@param timers GFTimer[]
function StepWindow.UpdateTimers(timers)
    local now = GetTime()
    for i, timer in ipairs(timers) do
        local bar = StepWindow.bars[i]
        local rest = math.max(0, timer.till - now)
        local seconds = math.ceil(rest)
        bar.fill:SetWidth(math.max(1, bar:GetWidth() * (1 - rest / (timer.till - timer.from))))
        bar.rest:SetText(("%d:%02d"):format(math.floor(seconds / 60), seconds % 60))
    end
end

---@param add fun(text: string, role: GFTextRole, color: GFColor, icon: string|nil, iconColor: GFColor|nil, box: string|nil): table
---@param step GFActiveStep
---@param line GFStepLine
---@param mark string|nil  after the text
---@return Button|table row
function StepWindow.AddLine(add, step, line, mark)
    local role = step.isMain and "body" or "note"
    local isDone = line.isDone and line.Toggle ~= nil
    if line.isHint and not isDone then
        -- Advice belongs to the task above: same edge, but no sign and a calm colour.
        local row = add(Theme.WithoutColors(line.text), "note", Theme.guide.hint, "")
        row.line = line
        return row
    end
    local icon, color = "dot-small", Theme.guide.muted
    if line.sign then
        local _, signColor = Theme.Sign(line.sign)
        icon, color = Theme.SignName(line.sign), signColor
    elseif line.icon then
        icon, color = line.icon, Theme.guide.accent
    end
    if isDone then
        icon, color = "done", Theme.guide.done
    end
    local box = line.Toggle and (isDone and "box-on" or "box") or nil
    local row = add((isDone and Theme.WithoutColors(line.text) or withCounts(line.text)) .. (mark or ""), role,
        isDone and Theme.guide.muted or step.isMain and Theme.guide.bright or Theme.guide.text, icon, color, box)
    row.line = line
    return row
end

--- Makes the ground as see-through as the player wants it.
function StepWindow.ApplyAlpha()
    local frame = StepWindow.frame
    local r, g, b = unpack(Theme.guide.background)
    local alpha = Settings.Get("trackerAlpha") / 100
    frame:SetBackdropColor(r, g, b, alpha)
    local edge = Theme.guide.border
    frame:SetBackdropBorderColor(edge[1], edge[2], edge[3], edge[4] * alpha)
    frame.facets:SetAlpha(alpha)
    frame.border:SetAlpha(alpha)
    frame.side:SetAlpha(alpha)
    StepWindow.list.ground:SetAlpha(alpha * StepWindow.list.ground.strength)
end

--- Applies the settings, also to the guide addon's own windows.
function StepWindow.Refresh()
    local frame = StepWindow.frame
    if not frame then
        return
    end
    StepWindow.ApplyAlpha()
    Floating.Scale(frame)
    StepWindow.Read()
    StepWindow.TidyUp()
end

--- Several windows with the same steps, or several arrows, only get in each other's way: those of
--- the guide addons stay away as long as GuideFusion runs. Their buttons and numbers do where it has own ones.
function StepWindow.TidyUp()
    for _, source in ipairs(Sources.Available()) do
        source.SetVisible(false, false,
            not (Settings.Get("useButtons") or Settings.Get("buttons")), not Settings.Get("worldRoute") and not StepWindow.isSmall,
            not Settings.Get("minimapRoute") and not StepWindow.isSmall)
    end
end
Settings.OnChange(StepWindow.Refresh)
