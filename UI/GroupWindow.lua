local _, ns = ...

local L, Theme, Settings, Floating = ns.L, ns.Theme, ns.Settings, ns.Floating
local Party, Sync, Adapter, Companion = ns.Party, ns.Sync, ns.RouteAdapter, ns.Companion

-- Where the others in the group are, and what somebody still has to do before all of them can
-- do the same step: a card for each of them. Stands beside the step window until the player puts it elsewhere.
---@class GFGroupWindow
---@field frame Frame|table|nil
---@field rows (Button|table)[]
---@field cards (Frame|table)[]
---@field signature string|nil
local GroupWindow = { rows = {}, cards = {} }
ns.GroupWindow = GroupWindow

local HEADER, PADDING, GAP, LINE_GAP = 32, 14, 8, 4
local BUTTON, ICON, DOCK_GAP = 20, 12, 9
local BADGE, BADGE_EDGE = 32, 2.5
-- How bright the ring is where the member is rested, compared to what is reached already.
-- With four others and much to say the cards say less, the rest is told by the mouse.
local MAX_HEIGHT, MOST_LINES = 350, 4

---@class GFGroupLayout
---@field width number
---@field edge number       from a card to the edge of the window
---@field gap number        between two cards
---@field room number       above and below what a card holds
---@field side number       left and right of it
---@field badge number
---@field isWhole boolean|nil  with everything there is to say below the head of a card
---@field hasHeader boolean
---@field hasNote boolean   what the member does
---@type table<string, GFGroupLayout>
local LAYOUTS = {
    full = { width = 290, edge = 8, gap = 5, room = 8, side = 8, badge = BADGE, isWhole = true, hasHeader = true, hasNote = true },
    compact = { width = 290, edge = 6, gap = 4, room = 5, side = 8, badge = BADGE, hasHeader = true, hasNote = true },
    ultra = { width = 250, edge = 5, gap = 2, room = 2, side = 5, badge = 24, hasHeader = false, hasNote = false },
}
local layout = LAYOUTS.full
-- What the player has chosen for the text of the cards. Larger text gets a wider window, so no more of it is cut off.
local textScale = 1

---@return number
local function windowWidth()
    return layout.width * math.max(1, textScale)
end

-- Texts may take several lines as long as there is room, otherwise each has one.
local NAME_HEIGHT, NOTE_HEIGHT, LINE_HEIGHT, MAX_TEXT = 17, 14, 18, 3
local READ_SECONDS = 0.5
local MAX_SHOWN_PROBLEMS = 3
local MAX_SHOWN_QUESTS = 8
local MAX_SHOWN_TASKS = 3
-- Distances to members: from here on somebody is with the player, and how coarse they are told.
local NEAR_YARDS, YARD_STEP = 40, 10
local TASK_ICONS = { a = "accept", c = "objective", t = "turnin" }

function GroupWindow.Create()
    local frame = CreateFrame("Frame", "GuideFusionGroup", UIParent, "BackdropTemplate")
    GroupWindow.frame, GroupWindow.rows, GroupWindow.cards, GroupWindow.signature = frame, {}, {}, nil
    frame:SetFrameStrata("MEDIUM")
    frame:SetSize(windowWidth(), HEADER)
    Theme.Panel(frame, Theme.colors.background)
    frame.border = Theme.Border(frame)
    local facets = Theme.Facets(frame, HEADER + 20, 0.4)
    facets:SetPoint("TOPLEFT", 1, -1)
    facets:SetPoint("TOPRIGHT", -1, -1)
    frame.facets = facets
    -- The edge the stored place counts from; the setting takes over once the window is filled.
    local place = GuideFusionDB.floating and GuideFusionDB.floating.party
    frame.growsDown, frame.growsUp, frame.docks = true, place ~= nil and place[1] == "BOTTOMLEFT", true
    Floating.Attach(frame, "party", { "RIGHT", -380, 0 })
    frame.title = Theme.Text(frame, "body", Theme.colors.bright)
    frame.title:SetPoint("LEFT", frame, "TOPLEFT", PADDING, -HEADER / 2)
    frame.title:SetText(L.PARTY_TITLE)
    frame.sync = Theme.GlyphButton(frame, BUTTON, "steps", function() GroupWindow.ToggleSync() end, function(tooltip)
        tooltip:SetText(Sync.isLeader and L.SYNC_STOP or L.SYNC_START)
        tooltip:AddLine(L.SYNC_START_HINT, unpack(Theme.colors.text))
    end)
    frame.more = Theme.GlyphButton(frame, BUTTON, "more", GroupWindow.ShowMenu, function(tooltip) tooltip:SetText(L.MENU) end)
    frame.more:SetPoint("RIGHT", frame, "TOPRIGHT", -PADDING + 5, -HEADER / 2)
    frame.sync:SetPoint("RIGHT", frame.more, "LEFT", -2, 0)
    frame:SetScript("OnMouseUp", function(_, mouse)
        if mouse == "RightButton" then
            GroupWindow.ShowMenu()
        end
    end)
    frame.leads = Theme.Text(frame, "small", Theme.colors.muted)
    frame.leads:SetPoint("LEFT", frame.title, "RIGHT", GAP, -1)
    frame.leads:SetPoint("RIGHT", frame.sync, "LEFT", -GAP / 2, 0)
    frame.leads:SetJustifyH("LEFT")
    frame.body = CreateFrame("Frame", nil, frame) -- lifts the rows above the cards
    frame.body:SetAllPoints()
    frame.rule = Theme.Rule(frame)
    frame.rule:SetPoint("TOPLEFT", 1, -HEADER)
    frame.rule:SetPoint("TOPRIGHT", -1, -HEADER)
    frame.rule:SetHeight(1)
    frame.tab = ns.GuideTabs.NewMenu(frame, Theme.colors, GroupWindow.ShowMenu)
    frame.header = { facets, frame.title, frame.sync, frame.more, frame.leads, frame.rule }
    frame:Hide()

    local driver, clock = CreateFrame("Frame"), 0
    driver:SetScript("OnUpdate", function(_, elapsed)
        clock = clock + elapsed
        if clock >= READ_SECONDS then
            clock = 0
            GroupWindow.Read()
        end
    end)
    GroupWindow.Refresh()
end

--- What the smallest view has no buttons for, and the views themselves.
function GroupWindow.ShowMenu()
    ---@type GFMenuRow[]
    local rows = {
        { text = Sync.isLeader and L.SYNC_STOP or L.SYNC_START, icon = "steps", onClick = GroupWindow.ToggleSync },
        { isRule = true },
    }
    for _, view in ipairs({ "full", "compact", "ultra" }) do
        rows[#rows + 1] = {
            text = L["CHOICE_" .. view], color = view == Settings.Get("partyView") and Theme.colors.accent or nil,
            onClick = function() Settings.Set("partyView", view) end,
        }
    end
    GroupWindow.menu = GroupWindow.menu or ns.Menu.New(UIParent)
    GroupWindow.menu:Show(rows)
end

function GroupWindow.ToggleSync()
    if Sync.isLeader then
        Sync.Stop()
        Settings.PlaySound("switch")
    elseif Sync.Start() then
        Settings.PlaySound("start")
    end
    GroupWindow.Read()
end

---@param index number
---@return Frame|table
local function getCard(index)
    local card = GroupWindow.cards[index]
    if not card then
        card = CreateFrame("Frame", nil, GroupWindow.frame)
        Theme.Card(card, Theme.colors.quiet)
        GroupWindow.cards[index] = card
    end
    return card
end

--- The level on a round ground. The ring around it has the colour of the class and shows the way to the next level.
---@param row Button|table
local function addBadge(row)
    row.badge = CreateFrame("Frame", nil, row)
    row.badge.track = Theme.Texture(row.badge, "BACKGROUND", Theme.Media("disc"), Theme.colors.track)
    row.badge.track:SetAllPoints()
    row.badge.rested = Theme.Sector(row.badge, BADGE, 1)
    row.badge.worth = Theme.Sector(row.badge, BADGE, 2)
    row.badge.reached = Theme.Sector(row.badge, BADGE, 3)
    row.badge.worth:SetColor(Theme.colors.worth)
    row.badge.rested:SetColor(Theme.colors.rested)
    local face = CreateFrame("Frame", nil, row.badge)
    face:SetFrameLevel(row.badge:GetFrameLevel() + 4)
    face:SetAllPoints()
    row.badge.ground = Theme.Texture(face, "BORDER", Theme.Media("disc"), Theme.colors.sunken)
    row.badge.ground:SetPoint("TOPLEFT", BADGE_EDGE, -BADGE_EDGE)
    row.badge.ground:SetPoint("BOTTOMRIGHT", -BADGE_EDGE, BADGE_EDGE)
    row.badge.count = Theme.Text(face, "body", Theme.colors.bright)
    row.badge.count:SetPoint("CENTER")
end

--- Where the texts of a card begin, right of the badge.
---@return number
local function textLeft()
    return layout.side + layout.badge + 9
end

---@param index number
---@return Button|table
local function getRow(index)
    local row = GroupWindow.rows[index]
    if row then
        return row
    end
    local frame = GroupWindow.frame
    row = CreateFrame("Button", nil, frame.body)
    row.wash = Theme.Texture(row, "BACKGROUND", Theme.Media("fade"), Theme.colors.hover)
    row.wash:SetAllPoints()
    row.wash:Hide()
    row.icon = Theme.Texture(row, "ARTWORK", nil, Theme.colors.muted)
    row.icon:SetSize(ICON, ICON)
    row.text = Theme.Text(row, "body", Theme.colors.text)
    row.note = Theme.Text(row, "note", Theme.colors.text)
    row.note:SetPoint("TOPLEFT", row.text, "BOTTOMLEFT", 0, -LINE_GAP + 1)
    row.side = Theme.Text(row, "small", Theme.colors.muted)
    addBadge(row)
    row:SetScript("OnEnter", function()
        if row.onClick then
            ns.Motion.Light(row.wash, true)
        end
        if row.tip then
            ns.Tip:SetOwner(row, "ANCHOR_LEFT")
            ns.Tip:SetText(row.tip)
            if row.tellFigures then
                row.tellFigures()
                ns.Tip:AddGap()
            end
            for _, text in ipairs(row.about or {}) do
                ns.Tip:AddLine(text, unpack(Theme.colors.text))
            end
            if row.action then
                ns.Tip:AddLine(row.action, unpack(Theme.colors.accent))
            end
            ns.Tip:Show()
        end
    end)
    row:SetScript("OnLeave", function()
        ns.Motion.Light(row.wash, false)
        ns.Tip:Hide()
    end)
    row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    row:SetScript("OnClick", function(_, mouse)
        if mouse == "RightButton" then
            GroupWindow.ShowMenu()
        elseif row.onClick then
            row.onClick()
        end
    end)
    Floating.Forward(row, frame)
    GroupWindow.rows[index] = row
    return row
end

---@class GFGroupLine
---@field text string
---@field role GFTextRole
---@field color GFColor
---@field side string|nil       at the right edge
---@field sideColor GFColor|nil
---@field icon string|nil       Media name
---@field card number            lines with the same number share a card
---@field member GFPartyMember|nil  the head of a card
---@field note string|nil       below the text of a head
---@field tip string|nil
---@field tellFigures fun()|nil  adds the experience to the tip, read when the mouse gets there
---@field about string[]|nil    below the tip
---@field action string|nil     what a click does, at the end of the tip
---@field onClick fun()|nil
---@field experience GFExperience|nil  only in a head
---@field isCompany boolean|nil  says that the player accompanies the member
---@field isDetail boolean|nil   only good to know, the first to go where there is no room
---@field brief string|nil       what a detail tells with the head instead of its text

---@param member GFPartyMember
---@return GFColor
local function classColor(member)
    local color = RAID_CLASS_COLORS and RAID_CLASS_COLORS[member.class]
    return color and { color.r, color.g, color.b, 1 } or Theme.colors.bright
end

--- "6/8 Claws" and "8/8 Teeth", what is still open first. Each has a line of its own as long as they all fit.
---@param member GFPartyMember
---@return string|nil
local function countsOf(member)
    ---@type string[], string[]
    local open, done = {}, {}
    for _, count in ipairs(member.counts or {}) do
        local order = ns.QuestData.Orders(count.quest)[count.objective]
        if not (order and order.name) then
            return nil
        end
        local isDone = count.have >= count.need
        local list = isDone and done or open
        list[#list + 1] = Theme.InColor(count.have .. "/" .. count.need, isDone and Theme.colors.done or Theme.colors.accent) .. " " .. order.name
    end
    for _, text in ipairs(done) do
        open[#open + 1] = text
    end
    return #open > 0 and table.concat(open, #open <= MAX_TEXT and "\n" or ", ") or nil
end

--- How far somebody is, compared with the player.
---@param member GFPartyMember
---@return string side
---@return GFColor sideColor
---@return string|nil note
---@return string|nil whole  what the guide says, if the note is shorter
local function placeOf(member)
    local muted, place = Theme.colors.muted, member.place
    if not member.hasAddon then
        return L.PARTY_NO_ADDON, muted, nil
    elseif not place then
        return L.PARTY_NO_PLACE, muted, nil
    end
    local found = Adapter.FindPlace(place)
    if not found then
        local ref = place.guide ~= "" and Adapter.RefOfPlace(place) or nil
        return L.PARTY_OTHER, muted, (ref and Theme.GuideName(ref.name, ref) .. "  ·  " or "") .. L.PARTY_STEP:format(place.step, place.total)
    end
    local note = found.brief or found.text or L.PARTY_STEP:format(place.step, place.total)
    local whole = found.brief and found.text or nil
    local task = found.isMissing and member.goal and member.goal.tasks[1]
    note = task and Sync.TaskText(task) or note
    local counts = countsOf(member)
    if counts then
        note, whole = counts, found.text
    elseif member.need and member.need > 0 then
        note = Theme.InColor(member.have .. "/" .. member.need, Theme.colors.accent) .. "  " .. note
    elseif member.tasks > 1 then
        note = Theme.InColor(member.tasksDone .. "/" .. member.tasks, Theme.colors.accent) .. "  " .. note
    end
    if found.isMissing then
        return L.PARTY_ELSEWHERE, muted, note
    elseif found.ahead == 0 then
        return L.PARTY_SAME, Theme.colors.done, note, whole
    end
    return (found.ahead > 0 and L.PARTY_AHEAD or L.PARTY_BEHIND):format(math.abs(found.ahead)),
        found.ahead > 0 and Theme.colors.accent or Theme.colors.hint, note, whole
end

--- Experience of somebody who can still rise.
---@param member GFPartyMember
---@return GFExperience|nil
local function experienceOf(member)
    return member.level < ns.Composer.MAX_LEVEL and member.experience or nil
end

--- "92.039"
---@param number number
---@return string
local function grouped(number)
    local text = ("%d"):format(number)
    return (text:reverse():gsub("(%d%d%d)", "%1" .. L.THOUSANDS_SIGN):reverse():gsub("^%D", ""))
end

--- "50,9 %"
---@param share number
---@return string
local function percent(share)
    return (L.PERCENT:format(math.floor(share * 1000) / 10):gsub("%.", L.DECIMAL_SIGN))
end

---@param seconds number
---@return string
local function duration(seconds)
    local minutes = math.floor(seconds / 60)
    if minutes >= 60 then
        return L.TIME_HOURS:format(math.floor(minutes / 60), minutes % 60)
    end
    return L.TIME_MINUTES:format(minutes)
end

--- Adds the experience of a member and of their session to the tip. Who has an older GuideFusion tells only shares.
---@param member GFPartyMember
---@param experience GFExperience
local function tellFigures(member, experience)
    local figures = member.figures
    local rested = figures and figures.rested or experience.rested
    ns.Tip:AddPair(L.XP, figures and ("%s / %s (%s)"):format(grouped(figures.xp), grouped(figures.needed), percent(figures.xp / figures.needed))
        or percent(experience.share))
    if experience.worth and experience.worthXP then
        local isEnough = experience.share + experience.worth >= 1
        ns.Tip:AddPair(L.XP_WORTH, ("+%s (%s)"):format(grouped(experience.worthXP),
            isEnough and L.XP_WORTH_RISE:format(member.level + 1) or percent(experience.worth)), Theme.colors.worth)
    end
    ns.Tip:AddPair(L.XP_RESTED, rested <= 0 and "-" or "+" .. (figures and grouped(rested) or percent(rested)),
        rested > 0 and Theme.colors.restedText or nil)
    if not (figures and figures.seconds) then
        return
    end
    local seconds = figures.seconds + GetTime() - figures.at
    -- The first minute says nothing about an hour.
    local perHour = seconds >= 60 and figures.gained > 0 and figures.gained / seconds * 3600 or nil
    ns.Tip:AddGap()
    ns.Tip:AddPair(L.XP_SESSION_START, tostring(date("%H:%M", time() - math.floor(seconds))))
    ns.Tip:AddPair(L.XP_SESSION_TIME, duration(seconds))
    ns.Tip:AddPair(L.XP_SESSION, grouped(figures.gained))
    ns.Tip:AddPair(L.XP_PER_HOUR, perHour and grouped(perHour) or "-")
    ns.Tip:AddPair(L.XP_TO_LEVEL:format(member.level + 1), perHour and duration((figures.needed - figures.xp) / perHour * 3600) or "-")
end

--- How far away a member is.
---@param member GFPartyMember
---@return string|nil
local function distanceOf(member)
    local own = ns.Trip.PlayerPoint()
    local wx, wy, instance = ns.World.Library():GetUnitWorldPosition(member.unit)
    wx, wy, instance = ns.Plain(wx), ns.Plain(wy), ns.Plain(instance)
    if not own or type(wx) ~= "number" or type(wy) ~= "number" or instance ~= own.instance then
        return nil
    end
    local yards = ns.Journey.Distance(own, { wx = wx, wy = wy, instance = instance })
    if not yards then
        return nil
    end
    return yards < NEAR_YARDS and L.PARTY_NEAR or L.PARTY_AWAY:format(L.YARDS:format(math.floor(yards / YARD_STEP + 0.5) * YARD_STEP))
end

--- Where a member is and how far from the next level, and all they do at their step.
---@param lines GFGroupLine[]
---@param member GFPartyMember
---@param note string|nil  said already
---@param distance string|nil
---@param card number
local function addDetails(lines, member, note, distance, card)
    local experience = experienceOf(member)
    local parts = { distance }
    if experience then
        parts[#parts + 1] = L.PARTY_RISE:format(100 - math.floor(experience.share * 100), member.level + 1)
    end
    if #parts > 0 then
        lines[#lines + 1] = {
            text = table.concat(parts, "  ·  "), role = "small", color = Theme.colors.muted, card = card, isDetail = true, brief = distance or "",
        }
    end
    -- A single task is what the step says anyway.
    local tasks = member.goal and member.goal.tasks or {}
    for i = 1, (#tasks > 1 or not Adapter.FindPlace(member.place or {})) and math.min(#tasks, MAX_SHOWN_TASKS) or 0 do
        local text, isCounted = Sync.TaskText(tasks[i]), false
        for _, count in ipairs(note and countsOf(member) == note and member.counts or {}) do
            isCounted = isCounted or tasks[i].kind == "c" and tasks[i].id == count.quest
        end
        if not isCounted and not (note and note:find(text, 1, true)) then
            lines[#lines + 1] = { text = text, role = "note", color = Theme.colors.text, icon = TASK_ICONS[tasks[i].kind], card = card, isDetail = true }
        end
    end
end

---@param lines GFGroupLine[]
---@param problems string[]
---@param isOwn boolean
---@param card number
local function addProblems(lines, problems, isOwn, card)
    for i, problem in ipairs(problems) do
        if i > MAX_SHOWN_PROBLEMS then
            break
        end
        local target = isOwn and Sync.TargetOf(problem) or nil
        local quest = not isOwn and Sync.Shareable(problem) or nil
        local isShared = quest ~= nil and Sync.IsShared(quest)
        lines[#lines + 1] = {
            text = Sync.Describe(problem), role = "note", color = Theme.colors.hint, icon = target and "pin" or problem:sub(1, 1) == "x" and "alert" or "accept", card = card,
            action = target and L.SYNC_SHOW_WAY or quest and L.SYNC_SHARE_HINT or nil,
            side = quest and (isShared and L.SYNC_SHARED or L.SYNC_SHARE) or nil,
            sideColor = isShared and Theme.colors.muted or Theme.colors.accent,
            onClick = quest and not isShared and function()
                Sync.Share(quest)
                Settings.PlaySound("switch")
                GroupWindow.Read()
            end or target and function()
                ns.Trip.SetTarget(target)
                Settings.PlaySound("switch")
            end or nil,
        }
    end
end

--- Says that somebody's guide is not quite the same, and what is different.
---@param member GFPartyMember
---@return string|nil text
---@return string[]|nil about
local function differenceOf(member)
    local difference = Sync.Difference(member)
    if not difference then
        return nil, nil
    end
    ---@type string[]
    local about = {}
    ---@param ids number[]
    ---@param title string
    ---@param lacking GFPartyMember|nil
    local function list(ids, title, lacking)
        about[#about + 1] = #ids > 0 and Theme.InColor(title, Theme.colors.accent) or nil
        for i = 1, math.min(#ids, MAX_SHOWN_QUESTS) do
            local reason = Sync.ReasonOf(ids[i], lacking)
            about[#about + 1] = Sync.QuestName(ids[i]) .. (reason and Theme.InColor("  " .. reason, Theme.colors.muted) or "")
        end
        about[#about + 1] = #ids > MAX_SHOWN_QUESTS and L.DIFF_MORE:format(#ids - MAX_SHOWN_QUESTS) or nil
    end
    list(difference.theirs, L.DIFF_ONLY:format(member.shown), nil)
    list(difference.mine, L.DIFF_ONLY_YOU, member)
    local count = #difference.theirs + #difference.mine
    return difference.isLength and L.DIFF_STEPS or L.DIFF_QUESTS:format(count), about
end

--- Goes along with a member, or ends it.
---@param member GFPartyMember
local function toggleCompany(member)
    if Companion.name == member.name then
        Companion.Decline()
    elseif Companion.Start(member) then
        Settings.PlaySound("start")
    end
    GroupWindow.Read()
end

--- What the player can do about a guide that leads elsewhere, in one line with the reason.
---@param lines GFGroupLine[]
---@param member GFPartyMember
---@param isSynced boolean  with the guide of this member
---@param card number
local function addCompany(lines, member, isSynced, card)
    local isCompany = Companion.name == member.name
    ---@type string|nil, string[]|nil
    local reason, about
    if isSynced and not isCompany then
        reason, about = differenceOf(member)
    end
    if not (isCompany or reason or Companion.IsApart(member)) or not (isCompany or reason or Companion.CanStart(member)) then
        return
    end
    -- Whoever is at a step of the own guide goes the same way anyway. A click on the name still does it.
    local canGo = Companion.IsApart(member) and Companion.CanStart(member)
    lines[#lines + 1] = {
        isCompany = isCompany, text = isCompany and L.COMPANY_NOW or reason or L.COMPANY_APART, role = "note", card = card,
        color = isCompany and Theme.colors.done or Theme.colors.hint, icon = isCompany and "people" or "branch",
        side = isCompany and L.COMPANY_END or canGo and L.COMPANY_GO or nil, sideColor = Theme.colors.accent,
        tip = reason and L.DIFF_HINT or isCompany and L.COMPANY_ACTIVE_HINT or L.COMPANY_HINT, about = about,
        action = reason and canGo and L.COMPANY_HINT or nil,
        onClick = (isCompany or canGo) and function() toggleCompany(member) end or nil,
    }
end

--- What the player has to do for the step everyone shall do together. Nothing if they are at it already.
---@param lines GFGroupLine[]
local function addSync(lines)
    local place = Sync.place
    if not place or not (Sync.isLeader or Sync.leader) or Companion.name then
        return
    end
    local found = Adapter.FindPlace(place)
    local isThere = found ~= nil and (found.ahead == 0 or found.isMissing == true)
    if isThere and #Sync.problems == 0 then
        return
    end
    local name = L.SYNC_YOU
    for _, member in ipairs(Party.members) do
        name = member.name == Sync.leader and member.shown or name
    end
    lines[#lines + 1] = {
        text = L.SYNC_TITLE:format(name), role = "small", color = Theme.colors.accent, card = 0,
        side = ("%d / %d"):format(place.step, place.total),
    }
    if found and found.text and not isThere then
        lines[#lines + 1] = { text = found.text, role = "body", color = Theme.colors.bright, card = 0 }
    elseif not found then
        for i, task in ipairs(Sync.tasks) do
            if i <= MAX_SHOWN_PROBLEMS then
                lines[#lines + 1] = { text = Sync.TaskText(task), role = "body", color = Theme.colors.bright, card = 0 }
            end
        end
    end
    local canHelp = false
    for _, problem in ipairs(Sync.problems) do
        canHelp = canHelp or problem:sub(1, 1) ~= "x"
    end
    if canHelp then
        lines[#lines + 1] = { text = L.SYNC_YOU_NEED, role = "small", color = Theme.colors.muted, card = 0 }
    end
    addProblems(lines, Sync.problems, true, 0)
    if Sync.leader and not isThere and Sync.GuideRef() then
        lines[#lines + 1] = {
            text = found and L.SYNC_GO or L.SYNC_OPEN, role = "note", color = Theme.colors.accent, icon = found and "play" or "plus", card = 0,
            onClick = function()
                ns.Tabs.Report(Sync.Follow())
                GroupWindow.Read()
            end,
        }
    elseif Sync.leader and not found and place.guide ~= "" then
        lines[#lines + 1] = { text = L.SYNC_NO_GUIDE, role = "note", color = Theme.colors.muted, card = 0 }
    end
end

---@return GFGroupLine[]
function GroupWindow.Lines()
    ---@type GFGroupLine[]
    local lines = {}
    addSync(lines)
    local isSynced = Sync.isLeader or Sync.leader ~= nil
    for card, member in ipairs(Party.members) do
        local side, sideColor, note, whole = placeOf(member)
        local placed = note
        local distance = distanceOf(member)
        local experience = experienceOf(member)
        local answer = member.answer
        if member.company then
            side, sideColor, note = "", Theme.colors.muted, member.company == Party.OwnName() and L.COMPANY_WITH_YOU
                or L.COMPANY_WITH_OTHER:format(member.company)
        elseif answer and answer.state ~= "yes" then
            note = answer.state == "asked" and L.PARTY_ASKED or L["PARTY_ANSWER_" .. answer.state]
        end
        -- Where nothing is known about the step, at least where they are.
        if not note then
            note, distance = distance, nil
        end
        local isCompany = Companion.name == member.name
        local canClick = isCompany or Companion.CanStart(member)
        lines[#lines + 1] = {
            text = member.shown, role = "heading", color = classColor(member), side = side, sideColor = sideColor, card = card,
            member = member, note = note, experience = experience, tip = member.name,
            about = whole and note == placed and { whole } or nil,
            tellFigures = experience and function() tellFigures(member, experience) end or nil,
            action = canClick and (isCompany and L.COMPANY_CLICK_END or L.COMPANY_CLICK) or nil,
            onClick = canClick and function() toggleCompany(member) end or nil,
        }
        addDetails(lines, member, note, distance, card)
        addCompany(lines, member, isSynced and (Sync.isLeader or member.name == Sync.leader), card)
        if isSynced and member.hasAddon and member.name ~= Sync.leader and member.problems and not member.company then
            if #member.problems == 0 and Sync.LacksStep(member) then
                lines[#lines + 1] = { text = L.SYNC_LACKS_STEP, role = "note", color = Theme.colors.hint, icon = "alert", card = card }
            elseif #member.problems == 0 then
                lines[#lines + 1] = { text = L.SYNC_READY, role = "note", color = Theme.colors.done, icon = "done", card = card }
            else
                addProblems(lines, member.problems, false, card)
            end
        end
    end
    return lines
end

---@param text FontString|table
---@param isWrapped boolean
---@param single number  height of one line
---@return number
local function heightOf(text, isWrapped, single)
    -- More of it would lie over the next line.
    text:SetMaxLines(isWrapped and MAX_TEXT or 1)
    return isWrapped and math.max(single, math.min(math.ceil(text:GetStringHeight()), single * MAX_TEXT)) or single
end

--- Head of a card: level, name, how far they are, and what they do.
---@param row Button|table
---@param line GFGroupLine
---@param isWrapped boolean
---@return number height
local function drawHead(row, line, isWrapped)
    local member = line.member --[[@as GFPartyMember]]
    local color, experience, badge = line.color or Theme.colors.bright, line.experience, layout.badge
    row.badge:SetSize(badge, badge)
    row.badge:SetPoint("TOPLEFT", layout.side, 0)
    row.badge.reached:SetSize(badge)
    row.badge.worth:SetSize(badge)
    row.badge.rested:SetSize(badge)
    Theme.StyleText(row.badge.count, badge < BADGE and "small" or "body", Theme.colors.bright)
    row.badge.reached:SetColor(color)
    -- Who cannot rise any more has a full ring. An empty one says that nothing is known.
    local reached = experience and experience.share or member.level >= ns.Composer.MAX_LEVEL and 1 or 0
    row.badge.reached:SetShare(reached)
    -- What quests give uses up no rest, so the rest begins behind it.
    local expected = reached + (experience and experience.worth or 0)
    row.badge.worth:SetShare(experience and experience.worth and expected or 0)
    row.badge.rested:SetShare(experience and experience.rested > 0 and expected + experience.rested or 0)
    row.badge.count:SetText(member.level > 0 and tostring(member.level) or "?")
    row.text:SetWordWrap(false)
    row.note:SetWordWrap(isWrapped)
    Theme.StyleText(row.note, "note", Theme.colors.text, textScale)
    row.note:SetWidth(windowWidth() - (layout.edge + layout.side) * 2 - layout.badge - 9)
    row.note:SetText((isWrapped and line.note or (line.note or ""):gsub("\n", ", ")))
    row.note:SetShown(layout.hasNote)
    local texts = NAME_HEIGHT * textScale
        + (layout.hasNote and line.note and LINE_GAP - 1 + heightOf(row.note, isWrapped, NOTE_HEIGHT * textScale) or 0)
    -- A single line stands in the middle of the badge.
    row.text:SetPoint("TOPLEFT", textLeft(), -math.max(0, (badge - texts) / 2))
    row.side:SetPoint("TOPRIGHT", -layout.side, -math.max(0, (badge - texts) / 2) - 2)
    return math.max(badge, texts)
end

--- A line below the head, or in the card about the player.
---@param row Button|table
---@param line GFGroupLine
---@param isWrapped boolean
---@return number height
local function drawLine(row, line, isWrapped)
    local left = line.card > 0 and textLeft() or layout.side
    row.text:SetWordWrap(isWrapped)
    row.icon:SetShown(line.icon ~= nil)
    if line.icon then
        row.icon:SetTexture(Theme.Media(line.icon))
        row.icon:SetVertexColor(unpack(line.color))
        -- Without cards everything stands in two columns: the icon below the badges, the text below the names.
        local column = not layout.hasHeader and textLeft() or nil
        row.icon:SetPoint("TOPLEFT", column and left + (layout.badge - ICON) / 2 or left,
            -LINE_GAP / 2 - 1 - ICON * (textScale - 1) / 2)
        left = column or left + ICON + 6
    end
    row.text:SetPoint("TOPLEFT", left, -LINE_GAP / 2)
    row.side:SetPoint("TOPRIGHT", -layout.side, -LINE_GAP / 2 - 1)
    row.text:SetWidth(windowWidth() - layout.edge * 2 - left - layout.side - (line.side and row.side:GetStringWidth() + GAP or 0))
    return heightOf(row.text, isWrapped, (LINE_HEIGHT - LINE_GAP) * textScale) + LINE_GAP
end

--- Leaves out what there is no room for, and tells it with the head of the card instead.
---@param lines GFGroupLine[]
---@param most number  lines below the head of each card
---@param hasDetails boolean
---@return GFGroupLine[]
local function shorten(lines, most, hasDetails)
    ---@type table<number, number>, table<number, GFGroupLine>, table<number, number>
    local used, heads, hidden = {}, {}, {}
    ---@type GFGroupLine[]
    local kept = {}
    ---@type number
    local own = 0
    for _, line in ipairs(lines) do
        own = own + (line.card == 0 and 1 or 0)
    end
    for i, line in ipairs(lines) do
        if not heads[line.card] then
            local head = {}
            for key, value in pairs(line) do
                head[key] = value
            end
            head.tip, head.about = line.tip or line.text, { unpack(line.about or {}) }
            if line.note then
                table.insert(head.about, 1, line.note)
            end
            heads[line.card], used[line.card] = head, 0
            kept[#kept + 1] = head
        else
            -- Of what the player has to do, the last line is the button. It stays.
            local isLast = line.card == 0 and (not lines[i + 1] or lines[i + 1].card ~= 0)
            local room = line.card == 0 and math.max(1, most) or most
            if own - 1 > room and line.card == 0 and not isLast then
                room = room - 1
            end
            if used[line.card] < room and (hasDetails or not line.isDetail) then
                used[line.card] = used[line.card] + 1
                kept[#kept + 1] = line
            else
                local head = heads[line.card]
                local text = line.brief or line.text
                if text ~= "" then
                    table.insert(head.about, text)
                end
                -- Only what asks for something is counted.
                if line.isCompany then
                    head.side, head.sideColor = line.text, line.color
                elseif line.color ~= Theme.colors.done and not line.isDetail then
                    hidden[line.card] = (hidden[line.card] or 0) + 1
                end
            end
        end
    end
    for card, count in pairs(hidden) do
        heads[card].text = heads[card].text .. Theme.InColor("  +" .. count, Theme.colors.hint)
    end
    -- One line for the player too: what can be done about the shared step.
    if not layout.hasHeader and kept[2] and kept[2].card == 0 then
        local head, line = table.remove(kept, 1), {}
        for key, value in pairs(kept[1]) do
            line[key] = value
        end
        line.tip, line.about = head.text, head.about
        kept[1] = line
    end
    return kept
end

--- Draws as much as fits.
---@param lines GFGroupLine[]
function GroupWindow.Draw(lines)
    layout = LAYOUTS[Settings.Get("partyView")] or LAYOUTS.full
    textScale = Settings.Get("partyText") / 100
    if not layout.isWhole then
        GroupWindow.DrawLines(shorten(lines, 0, false), false)
        return
    end
    -- Everything first, then without the details, then with shorter texts, and only then with fewer of them.
    for try = MOST_LINES + 2, 0, -1 do
        GroupWindow.DrawLines(shorten(lines, try > MOST_LINES and #lines or try, try == MOST_LINES + 2), try > MOST_LINES)
        if GroupWindow.frame:GetHeight() <= MAX_HEIGHT * math.max(1, textScale) then
            break
        end
    end
end

---@param lines GFGroupLine[]
---@param isWrapped boolean
function GroupWindow.DrawLines(lines, isWrapped)
    local frame, top, cards = GroupWindow.frame, (layout.hasHeader and HEADER + 1 or 0) + layout.edge, 0
    local width = windowWidth() - layout.edge * 2
    frame:SetWidth(windowWidth())
    for _, part in ipairs(frame.header) do
        part:SetShown(layout.hasHeader)
    end
    frame.tab:SetShown(not layout.hasHeader)
    ---@type Frame|table|nil, number
    local card, cardTop = nil, 0

    local function finishCard()
        if card then
            top = top + layout.room - LINE_GAP
            card:SetSize(width, top - cardTop)
            top = top + layout.gap
        end
    end

    for i, line in ipairs(lines) do
        if i == 1 or line.card ~= lines[i - 1].card then
            finishCard()
            cards = cards + 1
            card, cardTop = getCard(cards), top
            card:SetPoint("TOPLEFT", layout.edge, -top)
            card:SetShown(layout.hasHeader)
            top = top + layout.room
        end
        local row = getRow(i)
        row.onClick, row.tip, row.about, row.action = line.onClick, line.tip or line.text, line.about, line.action
        row.tellFigures = line.tellFigures
        Theme.StyleText(row.text, line.role, line.color, textScale)
        Theme.StyleText(row.side, "small", line.sideColor or Theme.colors.muted, textScale)
        row.side:SetText(line.side or "")
        row.text:ClearAllPoints()
        row.side:ClearAllPoints()
        row.text:SetText(line.text)
        row.badge:SetShown(line.member ~= nil)
        row.note:SetShown(line.member ~= nil)
        row.icon:SetShown(false)
        if line.member then
            row.text:SetWidth(width - textLeft() - layout.side - row.side:GetStringWidth() - GAP)
        end
        local height = line.member and drawHead(row, line, isWrapped) or drawLine(row, line, isWrapped)
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", layout.edge, -top)
        row:SetSize(width, height)
        row.wash:Hide()
        row:Show()
        top = top + height + (line.member and LINE_GAP or 0)
    end
    finishCard()
    for i = #lines + 1, #GroupWindow.rows do
        GroupWindow.rows[i]:Hide()
    end
    for i = cards + 1, #GroupWindow.cards do
        GroupWindow.cards[i]:Hide()
    end
    frame:SetHeight(top - layout.gap + layout.edge)
    frame.sync.icon:SetVertexColor(unpack(Sync.isLeader and Theme.colors.accent or Theme.colors.text))
    local leader = Sync.isLeader and L.SYNC_YOU_LEAD or nil
    for _, member in ipairs(Party.members) do
        leader = member.name == Sync.leader and L.SYNC_LEADS:format(member.shown) or leader
    end
    frame.leads:SetText(leader or "")
end

--- Reads the group and draws the window if something changed.
function GroupWindow.Read()
    local frame = GroupWindow.frame
    if not frame then
        return
    end
    local isPaused = ns.StepWindow.isSmall and Settings.Get("partyPause")
    if not Settings.Get("partyWindow") or isPaused or #Party.members == 0 then
        GroupWindow.signature = nil
        frame:Hide()
        return
    end
    local lines = GroupWindow.Lines()
    local parts = { tostring(Sync.isLeader), Sync.leader or "" }
    for _, line in ipairs(lines) do
        local experience = line.experience
        parts[#parts + 1] = experience and ("%.3f;%.3f;%.3f"):format(experience.share, experience.rested, experience.worth or 0) or ""
        parts[#parts + 1] = line.card .. line.text .. "|" .. (line.note or "") .. "|" .. (line.member and line.member.level or "") .. "|" .. (line.side or "") .. tostring(line.onClick ~= nil) .. table.concat(line.about or {}, "|")
    end
    local signature = table.concat(parts, "\n")
    if signature ~= GroupWindow.signature then
        GroupWindow.signature = signature
        GroupWindow.Draw(lines)
    end
    Floating.SetGrowth(frame, Settings.Get("partyGrow") == "growUp")
    GroupWindow.Dock()
    frame:Show()
    frame.tab:Place()
end

--- Left of the step window, or right of it where there is no room. The edges that stay where they are lie side by side.
function GroupWindow.Dock()
    local frame, steps = GroupWindow.frame, ns.StepWindow.frame
    if frame.isMoving or Floating.HasPlace(frame) or not (steps and steps:IsShown() and steps:GetLeft()) then
        return
    end
    local ratio = steps:GetEffectiveScale() / frame:GetEffectiveScale()
    local x, y = steps:GetLeft() * ratio - DOCK_GAP - frame:GetWidth(), (frame.growsUp and steps:GetBottom() or steps:GetTop()) * ratio
    if x < 0 then
        x = steps:GetRight() * ratio + DOCK_GAP
    end
    if frame.dockX ~= x or frame.dockY ~= y then
        frame.dockX, frame.dockY = x, y
        frame:ClearAllPoints()
        frame:SetPoint(frame.growsUp and "BOTTOMLEFT" or "TOPLEFT", UIParent, "BOTTOMLEFT", x, y)
    end
end

function GroupWindow.Refresh()
    if GroupWindow.frame then
        GroupWindow.signature = nil
        Floating.Scale(GroupWindow.frame)
        GroupWindow.Read()
    end
end
Settings.OnChange(GroupWindow.Refresh)
