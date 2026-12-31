local _, ns = ...

local L, Theme = ns.L, ns.Theme
local Floating, ScrollBar = ns.Floating, ns.ScrollBar

-- All steps of the running guide. It begins after the current one, which already stands in
-- the window above, and shows the earlier ones when scrolled back. Only the steps in sight have rows,
-- so guides of any length cost the same.
---@class GFStepList
---@field frame Frame|table
---@field first number        place in `indices` of the uppermost step
---@field isFollowing boolean  keeps the current step in sight until the player scrolls
---@field indices number[]
---@field signature string|nil
local List = {}
List.__index = List
ns.StepList = List

local PADDING, NUMBER_WIDTH, ROW_GAP, LINE_GAP = 14, 26, 11, 3
local ICON, ICON_ROOM = 12, 18
local CAPTION_HEIGHT, TEXT_SIZE = 26, 12
-- What is not up now steps back, also where the guide colours its text itself.
local IDLE_ALPHA, PASSED_ALPHA = 0.85, 0.5

---@param parent Frame|table  a floating window
---@param onMenu fun()        right click
---@return GFStepList
function List.New(parent, onMenu)
    local self = setmetatable({ first = 1, isFollowing = true, indices = {}, rows = {}, onMenu = onMenu }, List)
    local frame = CreateFrame("Frame", nil, parent)
    frame:SetClipsChildren(true)
    frame:EnableMouseWheel(true)
    frame:SetScript("OnMouseWheel", function(_, delta) self:ScrollTo(self.first - delta) end)
    self.window, self.frame = parent, frame
    -- Tone and hairline set the coming steps apart from the current one.
    self.ground = Theme.Texture(frame, "BACKGROUND", nil, Theme.guide.column)
    self.ground:SetAllPoints()
    self.rule = Theme.Rule(frame, Theme.guide)
    self.rule:SetPoint("TOPLEFT")
    self.rule:SetPoint("TOPRIGHT")
    self.caption = CreateFrame("Button", nil, frame)
    self.caption:SetPoint("TOPLEFT")
    self.caption:SetPoint("TOPRIGHT")
    self.caption:SetHeight(CAPTION_HEIGHT)
    self.caption.text = Theme.Text(self.caption, "small", Theme.guide.muted)
    self.caption.text:SetPoint("LEFT", PADDING, -2)
    self.caption:SetScript("OnClick", function()
        self.isFollowing = true
        self:Read(self.source, self.step, self.width, self.height)
    end)
    Floating.Forward(self.caption, parent)
    self.bar = ScrollBar.New(frame, function(share)
        self:ScrollTo(1 + math.floor(share * (#self.indices - 1) + 0.5))
    end, Theme.guide)
    frame:Hide()
    return self
end

---@param first number
function List:ScrollTo(first)
    self.first = math.max(1, math.min(#self.indices, first))
    self.isFollowing = false
    self:Read(self.source, self.step, self.width, self.height)
end

---@param index number
---@return Button|table
function List:GetRow(index)
    local row = self.rows[index]
    if row then
        return row
    end
    row = CreateFrame("Button", nil, self.frame)
    row.wash = Theme.Texture(row, "BACKGROUND", Theme.Media("fade"), Theme.guide.hover)
    row.wash:SetAllPoints()
    row.rule = Theme.Rule(row, Theme.guide)
    row.rule:SetPoint("BOTTOMLEFT", PADDING + NUMBER_WIDTH, 0)
    row.rule:SetPoint("BOTTOMRIGHT", -PADDING, 0)
    row.number = Theme.Text(row, "small", Theme.guide.muted)
    row.number:SetPoint("TOPLEFT", PADDING, -ROW_GAP / 2 - 1)
    ---@type { icon: Texture|table, text: FontString|table }[]
    row.parts = {}
    row:SetScript("OnEnter", function()
        ns.Motion.Light(row.wash, true)
        ns.Tip:SetOwner(row, "ANCHOR_LEFT")
        ns.Tip:SetText(L.STEP_OPTIONS)
        ns.Tip:Show()
    end)
    row:SetScript("OnLeave", function()
        ns.Motion.Light(row.wash, row.isActive)
        ns.Tip:Hide()
    end)
    row:SetScript("OnClick", function() self:ShowStepMenu(row.step) end)
    row:SetScript("OnMouseUp", function(_, button)
        if button == "RightButton" then
            self.onMenu()
        end
    end)
    Floating.Forward(row, self.window)
    self.rows[index] = row
    return row
end

--- Jumping asks first, a wrong click would lose the place in the guide.
---@param step number
function List:ShowStepMenu(step)
    local source = self.source
    self.menu = self.menu or ns.Menu.New(UIParent)
    self.menu:Show({
        { text = L.STEP_NUMBER:format(step) },
        { text = L.STEP_GO, onClick = function()
            self.isFollowing = true
            source.SetStep(step)
        end },
        { text = L.STEP_ON_MAP, onClick = function() ns.MainWindow:ShowStep(step) end },
    })
end

---@param row Button|table
---@param index number
---@return { icon: Texture|table, text: FontString|table }
local function getPart(row, index)
    local part = row.parts[index]
    if not part then
        part = { icon = Theme.Texture(row, "ARTWORK", nil, Theme.guide.muted), text = Theme.Text(row, "note", Theme.guide.text) }
        part.icon:SetSize(ICON, ICON)
        part.text:SetSpacing(2)
        part.text:SetWordWrap(true)
        row.parts[index] = part
    end
    return part
end

--- Every task has its sign in one column and its text, also of several lines, in the next.
---@param row Button|table
---@param step number
---@param lines GFListedLine[]
---@param isActive boolean
---@param isPassed boolean
---@param top number
---@return number height
function List:FillRow(row, step, lines, isActive, isPassed, top)
    row.step, row.isActive = step, isActive
    local scale = Theme.StepTextScale()
    -- Larger numbers need more room.
    local numbers = NUMBER_WIDTH * math.max(1, scale)
    Theme.StyleText(row.number, "small", isActive and Theme.guide.accent or Theme.guide.muted, scale)
    row.number:SetText(tostring(step))
    row.rule:SetPoint("BOTTOMLEFT", PADDING + numbers, 0)
    ns.Motion.SetLight(row.wash, isActive)
    local left, height = PADDING + numbers + ICON_ROOM, ROW_GAP / 2
    local alpha = isActive and 1 or isPassed and PASSED_ALPHA or IDLE_ALPHA
    for i, line in ipairs(lines) do
        local part = getPart(row, i)
        part.icon:SetShown(line.icon ~= nil)
        if line.icon then
            part.icon:SetTexture(Theme.Media(line.icon))
            part.icon:SetVertexColor(unpack(line.color == Theme.colors.muted and Theme.guide.muted or line.color))
            part.icon:SetPoint("TOPLEFT", left - ICON_ROOM, -height - 1 - TEXT_SIZE * (scale - 1) / 2)
            part.icon:SetAlpha(alpha)
        end
        Theme.StyleText(part.text, "note", isActive and Theme.guide.bright or Theme.guide.text, scale)
        part.text:SetAlpha(alpha)
        part.text:SetPoint("TOPLEFT", left, -height)
        part.text:SetWidth(self.width - left - PADDING)
        part.text:SetText(line.text)
        part.text:Show()
        height = height + math.max(ICON, math.ceil(part.text:GetStringHeight())) + LINE_GAP
    end
    for i = #lines + 1, #row.parts do
        row.parts[i].icon:Hide()
        row.parts[i].text:Hide()
    end
    height = height - LINE_GAP + ROW_GAP / 2
    row:ClearAllPoints()
    row:SetPoint("TOPLEFT", 0, -top)
    row:SetSize(self.width, height)
    row:Show()
    return height
end

---@param source GFSource
---@param step number   the current one
---@param width number
---@param height number
function List:Read(source, step, width, height)
    if self.step ~= step or self.source ~= source then
        self.isFollowing = true
    end
    self.source, self.step, self.width, self.height = source, step, width, height
    self.indices = source.GetStepList()
    if self.isFollowing then
        self.first = #self.indices
        for place, index in ipairs(self.indices) do
            if index > step and not select(2, source.GetStepText(index)) then
                self.first = place
                break
            end
        end
    end
    self.first = math.max(1, math.min(#self.indices, self.first))
    self.caption.text:SetText(self.isFollowing and L.COMING_UP or L.NOW)
    Theme.StyleText(self.caption.text, "small", self.isFollowing and Theme.guide.muted or Theme.guide.accent, Theme.StepTextScale())
    self.caption:EnableMouse(not self.isFollowing)
    local signature = self:Signature()
    if signature ~= self.signature then
        self:Draw()
        self.signature = self:Signature()
    end
    self.frame:Show()
end

--- What is in sight as one text, to notice changes.
---@return string
function List:Signature()
    local parts = { self.first, self.width, self.height, #self.indices, self.step, tostring(Theme.isForeign),
        Theme.StepTextScale() }
    for place = self.first, math.min(#self.indices, self.first + (self.used or 0)) do
        local text, isActive = self.source.GetStepText(self.indices[place])
        parts[#parts + 1] = (isActive and "+" or "-") .. text
    end
    return table.concat(parts, "\n")
end

---@param first number
---@return number used
---@return number top  lower edge of the last row
function List:FillFrom(first)
    local used, top = 0, CAPTION_HEIGHT
    while top < self.height and self.indices[first + used] do
        local index = self.indices[first + used]
        local lines, isActive = self.source.GetStepLines(index)
        used = used + 1
        top = top + self:FillRow(self:GetRow(used), index, lines, isActive, index < self.step and not isActive, top)
    end
    return used, top
end

function List:Draw()
    self.frame:SetSize(self.width, self.height)
    local used, top = self:FillFrom(self.first)
    -- At the end of the guide the list stays as full as it can without cutting the last step.
    while top < self.height and self.first > 1 do
        local before = self.first
        used, top = self:FillFrom(before - 1)
        if top > self.height then
            used = self:FillFrom(before)
            break
        end
        self.first = before - 1
    end
    self.used = used
    for i = used + 1, #self.rows do
        self.rows[i]:Hide()
    end
    local count = #self.indices
    local shown = self.height - CAPTION_HEIGHT
    self.bar:Place(CAPTION_HEIGHT, shown, count * shown / math.max(1, used), (self.first - 1) * shown / math.max(1, used))
end

function List:Hide()
    self.signature = nil
    self.frame:Hide()
end
