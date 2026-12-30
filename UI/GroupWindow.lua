local _, ns = ...

local L, Theme, Settings, Floating = ns.L, ns.Theme, ns.Settings, ns.Floating
local Party, Sync, Adapter = ns.Party, ns.Sync, ns.RouteAdapter

-- Where the others in the group are, and what somebody still has to do before all of them can
-- do the same step. Stands beside the step window until the player puts it elsewhere.
---@class GFGroupWindow
---@field frame Frame|table|nil
---@field rows (Button|table)[]
---@field signature string|nil
local GroupWindow = { rows = {} }
ns.GroupWindow = GroupWindow

local WIDTH, HEADER, PADDING, GAP, LINE_GAP = 280, 32, 14, 8, 4
local BUTTON, ICON, INDENT, DOCK_GAP = 20, 12, 20, 9
local READ_SECONDS = 0.5
local MAX_SHOWN_PROBLEMS = 3
local MAX_SHOWN_QUESTS = 8

function GroupWindow.Create()
    local frame = CreateFrame("Frame", "GuideFusionGroup", UIParent, "BackdropTemplate")
    GroupWindow.frame, GroupWindow.rows, GroupWindow.signature = frame, {}, nil
    frame:SetFrameStrata("MEDIUM")
    frame:SetSize(WIDTH, HEADER)
    Theme.Panel(frame, Theme.colors.background)
    frame.border = Theme.Border(frame)
    local facets = Theme.Facets(frame, HEADER + 20, 0.4)
    facets:SetPoint("TOPLEFT", 1, -1)
    facets:SetPoint("TOPRIGHT", -1, -1)
    frame.facets = facets
    frame.growsDown = true
    Floating.Attach(frame, "party", { "RIGHT", -380, 0 })
    frame.title = Theme.Text(frame, "body", Theme.colors.bright)
    frame.title:SetPoint("LEFT", frame, "TOPLEFT", PADDING, -HEADER / 2)
    frame.title:SetText(L.PARTY_TITLE)
    frame.sync = Theme.GlyphButton(frame, BUTTON, "steps", function() GroupWindow.ToggleSync() end, function(tooltip)
        tooltip:SetText(Sync.isLeader and L.SYNC_STOP or L.SYNC_START)
        tooltip:AddLine(L.SYNC_START_HINT, unpack(Theme.colors.text))
    end)
    frame.sync:SetPoint("RIGHT", frame, "TOPRIGHT", -PADDING + 5, -HEADER / 2)
    frame.rule = Theme.Rule(frame)
    frame.rule:SetPoint("TOPLEFT", 1, -HEADER)
    frame.rule:SetSize(WIDTH - 2, 1)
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
---@return Button|table
local function getRow(index)
    local row = GroupWindow.rows[index]
    if row then
        return row
    end
    local frame = GroupWindow.frame
    row = CreateFrame("Button", nil, frame)
    row.wash = Theme.Texture(row, "BACKGROUND", Theme.Media("fade"), Theme.colors.hover)
    row.wash:SetAllPoints()
    row.wash:Hide()
    row.icon = Theme.Texture(row, "ARTWORK", nil, Theme.colors.muted)
    row.icon:SetSize(ICON, ICON)
    row.text = Theme.Text(row, "body", Theme.colors.text)
    row.text:SetWordWrap(true)
    row.side = Theme.Text(row, "small", Theme.colors.muted)
    row.side:SetPoint("TOPRIGHT", -PADDING, -LINE_GAP)
    row:SetScript("OnEnter", function()
        if row.onClick then
            ns.Motion.Light(row.wash, true)
        end
        if row.tip then
            ns.Tip:SetOwner(row, "ANCHOR_LEFT")
            ns.Tip:SetText(row.tip)
            for _, text in ipairs(row.about or {}) do
                ns.Tip:AddLine(text, unpack(Theme.colors.text))
            end
            ns.Tip:Show()
        end
    end)
    row:SetScript("OnLeave", function()
        ns.Motion.Light(row.wash, false)
        ns.Tip:Hide()
    end)
    row:SetScript("OnClick", function()
        if row.onClick then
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
---@field isIndented boolean|nil
---@field gap number|nil        room above it
---@field tip string|nil
---@field about string[]|nil    below the tip
---@field onClick fun()|nil

---@param member GFPartyMember
---@return GFColor
local function classColor(member)
    local color = RAID_CLASS_COLORS and RAID_CLASS_COLORS[member.class]
    return color and { color.r, color.g, color.b, 1 } or Theme.colors.bright
end

--- How far somebody is, compared with the player.
---@param member GFPartyMember
---@return string side
---@return GFColor sideColor
---@return string|nil note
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
    local note = found.text or L.PARTY_STEP:format(place.step, place.total)
    if member.need and member.need > 0 then
        note = note .. "  " .. Theme.InColor(member.have .. "/" .. member.need, Theme.colors.accent)
    elseif member.tasks > 1 then
        note = note .. "  " .. Theme.InColor(member.tasksDone .. "/" .. member.tasks, Theme.colors.accent)
    end
    if found.isMissing then
        return L.PARTY_ELSEWHERE, muted, note
    elseif found.ahead == 0 then
        return L.PARTY_SAME, Theme.colors.done, note
    end
    return (found.ahead > 0 and L.PARTY_AHEAD or L.PARTY_BEHIND):format(math.abs(found.ahead)),
        found.ahead > 0 and Theme.colors.accent or Theme.colors.hint, note
end

---@param lines GFGroupLine[]
---@param problems string[]
---@param isOwn boolean
local function addProblems(lines, problems, isOwn)
    for i, problem in ipairs(problems) do
        if i > MAX_SHOWN_PROBLEMS then
            break
        end
        local target = isOwn and Sync.TargetOf(problem) or nil
        local quest = not isOwn and Sync.Shareable(problem) or nil
        local isShared = quest ~= nil and Sync.IsShared(quest)
        lines[#lines + 1] = {
            text = Sync.Describe(problem), role = "note", color = Theme.colors.hint, icon = target and "pin" or "accept", isIndented = true,
            tip = target and L.SYNC_SHOW_WAY or quest and L.SYNC_SHARE_HINT or nil,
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
---@param lines GFGroupLine[]
---@param member GFPartyMember
local function addDifference(lines, member)
    local difference = Sync.Difference(member)
    if not difference then
        return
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
    lines[#lines + 1] = {
        text = difference.isLength and L.DIFF_STEPS or L.DIFF_QUESTS:format(count), role = "note", color = Theme.colors.hint,
        icon = "alert", isIndented = true, tip = L.DIFF_HINT, about = about,
    }
end

--- The step everyone shall do together.
---@param lines GFGroupLine[]
local function addSync(lines)
    local place = Sync.place
    if not place or not (Sync.isLeader or Sync.leader) then
        return
    end
    local name = L.SYNC_YOU
    for _, member in ipairs(Party.members) do
        name = member.name == Sync.leader and member.shown or name
    end
    lines[#lines + 1] = {
        text = L.SYNC_TITLE:format(name), role = "small", color = Theme.colors.accent, gap = GAP,
        side = ("%d / %d"):format(place.step, place.total),
    }
    local found = Adapter.FindPlace(place)
    if found and found.text then
        lines[#lines + 1] = { text = found.text, role = "body", color = Theme.colors.bright }
    else
        for i, task in ipairs(Sync.tasks) do
            if i <= MAX_SHOWN_PROBLEMS then
                lines[#lines + 1] = { text = Sync.TaskText(task), role = "body", color = Theme.colors.bright }
            end
        end
    end
    if Sync.leader and found and not found.isSame then
        lines[#lines + 1] = { text = L.SYNC_NO_STEP, role = "note", color = Theme.colors.hint, icon = "alert", isIndented = true }
    end
    if #Sync.problems > 0 then
        lines[#lines + 1] = { text = L.SYNC_YOU_NEED, role = "small", color = Theme.colors.muted, gap = 2 }
        addProblems(lines, Sync.problems, true)
    end
    if Sync.leader and not (found and found.ahead == 0) and Sync.GuideRef() then
        lines[#lines + 1] = {
            text = found and L.SYNC_GO or L.SYNC_OPEN, role = "note", color = Theme.colors.accent, icon = found and "play" or "plus", isIndented = true,
            onClick = function()
                ns.Tabs.Report(Sync.Follow())
                GroupWindow.Read()
            end,
        }
    elseif Sync.leader and not found and place.guide ~= "" then
        lines[#lines + 1] = { text = L.SYNC_NO_GUIDE, role = "note", color = Theme.colors.muted }
    end
end

---@return GFGroupLine[]
function GroupWindow.Lines()
    ---@type GFGroupLine[]
    local lines = {}
    addSync(lines)
    local isSynced = Sync.isLeader or Sync.leader ~= nil
    for _, member in ipairs(Party.members) do
        local side, sideColor, note = placeOf(member)
        local answer = member.answer
        if answer and answer.state ~= "yes" then
            note = answer.state == "asked" and L.PARTY_ASKED or L["PARTY_ANSWER_" .. answer.state]
        end
        lines[#lines + 1] = {
            text = member.shown .. "  " .. Theme.InColor(tostring(member.level), Theme.colors.muted), role = "body",
            color = classColor(member), side = side, sideColor = sideColor, gap = GAP,
        }
        lines[#lines + 1] = note and { text = note, role = "note", color = Theme.colors.text } or nil
        if isSynced and (Sync.isLeader or member.name == Sync.leader) then
            addDifference(lines, member)
        end
        if isSynced and member.hasAddon and member.name ~= Sync.leader and member.problems then
            if #member.problems == 0 and Sync.LacksStep(member) then
                lines[#lines + 1] = { text = L.SYNC_LACKS_STEP, role = "note", color = Theme.colors.hint, icon = "alert", isIndented = true }
            elseif #member.problems == 0 then
                lines[#lines + 1] = { text = L.SYNC_READY, role = "note", color = Theme.colors.done, icon = "done", isIndented = true }
            else
                addProblems(lines, member.problems, false)
            end
        end
    end
    return lines
end

---@param lines GFGroupLine[]
function GroupWindow.Draw(lines)
    local frame, top = GroupWindow.frame, HEADER + 1
    for i, line in ipairs(lines) do
        local row = getRow(i)
        top = top + (line.gap or 0)
        row.onClick, row.tip, row.about = line.onClick, line.tip, line.about
        Theme.StyleText(row.text, line.role, line.color)
        Theme.StyleText(row.side, "small", line.sideColor or Theme.colors.muted)
        row.side:SetText(line.side or "")
        local left = PADDING + (line.isIndented and INDENT or 0)
        row.text:ClearAllPoints()
        row.text:SetPoint("TOPLEFT", left, -LINE_GAP / 2)
        row.text:SetWidth(WIDTH - left - PADDING - (line.side and row.side:GetStringWidth() + GAP or 0))
        row.text:SetText(line.text)
        row.icon:SetShown(line.icon ~= nil)
        if line.icon then
            row.icon:SetTexture(Theme.Media(line.icon))
            row.icon:SetVertexColor(unpack(line.color))
            row.icon:SetPoint("TOPLEFT", PADDING, -LINE_GAP / 2 - 1)
        end
        local height = math.ceil(row.text:GetStringHeight()) + LINE_GAP
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", 1, -top)
        row:SetSize(WIDTH - 2, height)
        row.wash:Hide()
        row:Show()
        top = top + height
    end
    for i = #lines + 1, #GroupWindow.rows do
        GroupWindow.rows[i]:Hide()
    end
    frame:SetHeight(top + GAP)
    frame.sync.icon:SetVertexColor(unpack(Sync.isLeader and Theme.colors.accent or Theme.colors.text))
end

--- Reads the group and draws the window if something changed.
function GroupWindow.Read()
    local frame = GroupWindow.frame
    if not frame then
        return
    end
    if not Settings.Get("partyWindow") or #Party.members == 0 then
        GroupWindow.signature = nil
        frame:Hide()
        return
    end
    local lines = GroupWindow.Lines()
    local parts = { tostring(Sync.isLeader) }
    for _, line in ipairs(lines) do
        parts[#parts + 1] = line.text .. "|" .. (line.side or "") .. tostring(line.onClick ~= nil) .. table.concat(line.about or {}, "|")
    end
    local signature = table.concat(parts, "\n")
    if signature ~= GroupWindow.signature then
        GroupWindow.signature = signature
        GroupWindow.Draw(lines)
    end
    GroupWindow.Dock()
    frame:Show()
end

--- Left of the step window, or right of it where there is no room.
function GroupWindow.Dock()
    local frame, steps = GroupWindow.frame, ns.StepWindow.frame
    if frame.isMoving or Floating.HasPlace(frame) or not (steps and steps:IsShown() and steps:GetLeft()) then
        return
    end
    local ratio = steps:GetEffectiveScale() / frame:GetEffectiveScale()
    local x, y = steps:GetLeft() * ratio - DOCK_GAP - WIDTH, steps:GetTop() * ratio
    if x < 0 then
        x = steps:GetRight() * ratio + DOCK_GAP
    end
    if frame.dockX ~= x or frame.dockY ~= y then
        frame.dockX, frame.dockY = x, y
        frame:ClearAllPoints()
        frame:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", x, y)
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
