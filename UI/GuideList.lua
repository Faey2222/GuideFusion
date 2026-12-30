local _, ns = ...

local Theme = ns.Theme

---@class GFListRow
---@field text string
---@field label string|nil      shorter text for the row, the tooltip shows the full one
---@field badge string|nil      levels, in a box before the text
---@field badgeColor GFColor|nil
---@field isSection boolean|nil  title above several rows
---@field isSource boolean|nil   title above several groups, with a line that runs out beside it
---@field isGap boolean|nil      empty line
---@field isDivider boolean|nil  line between two kinds of rows
---@field isGroup boolean|nil    title of rows that belong together, on a hairline
---@field isOpen boolean|nil     only of titles that can be folded
---@field note string|nil      extra tooltip text
---@field isHeader boolean|nil
---@field isHint boolean|nil   explanation that may take several lines
---@field icon string|nil       Media name
---@field picture number|string|nil  a texture of the game instead of an icon
---@field iconColor GFColor|nil
---@field hoverColor GFColor|nil  of the icon under the mouse
---@field tail string|nil      small text at the right edge
---@field tailIcon string|nil  Media name, at the right edge
---@field tailColor GFColor|nil
---@field indent number|nil    pixels
---@field isSelected boolean|nil
---@field isRunning boolean|nil  the guide the player is following
---@field color GFColor|nil
---@field control Frame|table|nil  child of the list that takes the place of the text
---@field span number|nil      lines the control needs
---@field action { icon: string, color: GFColor|nil, hint: string, onClick: fun() }|nil  small button at the right edge
---@field onClick fun()|nil
---@field onRightClick fun()|nil

-- Plain scrolling list. Only visible rows have frames, so long lists stay cheap.
---@class GFGuideList
---@field rows GFListRow[]
---@field slots GFListSlot[]           what stands in each line of the list
---@field slotOf table<number, number>  row -> its first line
---@field offsets table<string, number> scroll position per view
local List = {}
List.__index = List
ns.GuideList = List

---@class GFListSlot
---@field row GFListRow|nil  nil: covered by the hint above
---@field span number        lines the row needs

local ROW_HEIGHT = 28
local ICON_SIZE, CHEVRON_SIZE = 14, 9
-- Pictures of the game have a border of their own, which is cut off.
local PICTURE_SIZE, PICTURE_CROP = 18, 0.08
-- Text begins here, after a sign there.
local EDGE, TEXT_LEFT = 12, 36
local HINT_LINE, HINT_INSET, MAX_HINT_SPAN = 14, 12, 4
local SCROLL_ROOM = 8
-- Title of an addon: a gem in front, a line behind.
local GEM_SIZE, GEM_GAP, LINE_GAP = 7, 9, 12

---@param parent Frame|table
---@param width number
---@param height number
---@return GFGuideList
function List.New(parent, width, height)
    local self = setmetatable({
        rows = {}, slots = {}, slotOf = {}, buttons = {}, offset = 0, offsets = {}, inset = 0,
    }, List)
    self.frame = CreateFrame("Frame", nil, parent)
    self.frame:SetSize(width, height)
    self.frame:EnableMouseWheel(true)
    self.frame:SetScript("OnMouseWheel", function(_, delta)
        if not ns.Placement.OnWheel(delta) then
            self:ScrollTo(self.offset - delta * (IsShiftKeyDown() and self.visible - 1 or 3))
        end
    end)
    -- One mark for the selected row, so it can glide from one to the next.
    local ground = Theme.Texture(self.frame, "BACKGROUND", Theme.Media("fade"), Theme.colors.selected)
    ground:SetHeight(ROW_HEIGHT)
    self.ground = ground
    local edge = Theme.Texture(self.frame, "ARTWORK", nil, Theme.colors.accent)
    edge:SetSize(2, ROW_HEIGHT)
    self.marker = ns.Motion.NewMarker(function(top)
        ground:SetPoint("TOPLEFT", 0, -top)
        edge:SetPoint("TOPLEFT", 0, -top)
    end, function(isShown)
        ground:SetShown(isShown)
        edge:SetShown(isShown)
    end)
    self.ruler = Theme.Text(self.frame, "small", Theme.colors.muted)
    self.ruler:Hide()

    self.bar = ns.ScrollBar.New(self.frame, function(share)
        self:ScrollTo(math.floor(share * (#self.slots - self.visible) + 0.5))
    end)
    self:Resize(width, height)
    return self
end

--- The list is used in columns of different size.
---@param width number
---@param height number
function List:Resize(width, height)
    self.frame:SetSize(width, height)
    self.hintWidth = width - SCROLL_ROOM - HINT_INSET * 2
    self.ground:SetWidth(width - SCROLL_ROOM)
    self.rowCount = math.floor(height / ROW_HEIGHT)
    for i = #self.buttons + 1, self.rowCount do
        self.buttons[i] = self:CreateRow(i)
    end
    for i, button in ipairs(self.buttons) do
        button:SetSize(width - SCROLL_ROOM, ROW_HEIGHT)
        button.hint:SetWidth(self.hintWidth)
        if i > self.rowCount then
            button.row = nil
            button:Hide()
        end
    end
    local top, bottom = self.inset, self.insetBottom
    self.inset = nil
    self:SetInset(top, bottom)
end

---@param index number
---@return Button|table
function List:CreateRow(index)
    local button = CreateFrame("Button", nil, self.frame)
    button:SetPoint("TOPLEFT", 0, -(index - 1) * ROW_HEIGHT)
    button:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    button.wash = Theme.Texture(button, "BACKGROUND", Theme.Media("fade"), Theme.colors.hover)
    button.wash:SetAllPoints()
    button.wash:Hide()
    button.label = Theme.Text(button, "body", Theme.colors.text)
    button.rule = Theme.Rule(button)
    button.chevron = Theme.Texture(button, "ARTWORK", Theme.Media("expand"), Theme.colors.muted)
    button.chevron:SetSize(CHEVRON_SIZE, CHEVRON_SIZE)
    button.chevron:SetPoint("RIGHT", -EDGE, 0)
    button.badge = Theme.Badge(button)
    button.hint = Theme.Text(button, "small", Theme.colors.muted)
    button.hint:SetPoint("TOPLEFT", HINT_INSET, -8)
    button.hint:SetWordWrap(true)
    button.tail = Theme.Text(button, "small", Theme.colors.muted)
    button.gem = Theme.Texture(button, "ARTWORK", Theme.Media("diamond"), Theme.colors.accent)
    button.gem:SetSize(GEM_SIZE, GEM_SIZE)
    button.gem:SetPoint("LEFT", EDGE, 0)
    button.line = Theme.Texture(button, "ARTWORK", Theme.Media("fade"), Theme.colors.accent)
    button.line:SetHeight(1)
    button.line:SetPoint("LEFT", button.label, "RIGHT", LINE_GAP, 0)
    button.line:SetPoint("RIGHT", button.tail, "LEFT", -LINE_GAP, 0)
    button.tailIcon = Theme.Texture(button, "ARTWORK", nil, Theme.colors.done)
    button.tailIcon:SetSize(ICON_SIZE, ICON_SIZE)
    button.tailIcon:SetPoint("RIGHT", -EDGE, 0)
    button.icon = Theme.Texture(button, "ARTWORK", nil, Theme.colors.muted)
    button.icon:SetSize(ICON_SIZE, ICON_SIZE)
    local action = CreateFrame("Button", nil, button)
    button.action = action
    action:SetSize(ICON_SIZE + 10, ROW_HEIGHT)
    action.icon = Theme.Texture(action, "ARTWORK", nil, Theme.colors.muted)
    action.icon:SetSize(ICON_SIZE, ICON_SIZE)
    action.icon:SetPoint("CENTER")
    action:SetScript("OnClick", function() button.row.action.onClick() end)
    action:SetScript("OnEnter", function()
        action.icon:SetVertexColor(unpack(Theme.colors.bright))
        ns.Tip:SetOwner(action, "ANCHOR_RIGHT")
        ns.Tip:SetText(button.row.action.hint)
        ns.Tip:Show()
    end)
    action:SetScript("OnLeave", function()
        action.icon:SetVertexColor(unpack(button.row and button.row.action and button.row.action.color or Theme.colors.muted))
        ns.Tip:Hide()
    end)
    button:SetScript("OnClick", function(_, mouseButton)
        local row = button.row
        local action = row and (mouseButton == "RightButton" and row.onRightClick or
            mouseButton ~= "RightButton" and row.onClick)
        if action then
            action()
        end
    end)
    button:SetScript("OnEnter", function()
        local row = button.row
        if not row then
            return
        end
        if row.onClick and not row.isSelected then
            ns.Motion.Light(button.wash, true)
        end
        if row.hoverColor then
            button.icon:SetVertexColor(unpack(row.hoverColor))
        end
        if row.note or not row.isHint and button.label:IsTruncated() then
            ns.Tip:SetOwner(button, "ANCHOR_RIGHT")
            ns.Tip:SetText(row.text)
            if row.note then
                local r, g, b = unpack(Theme.colors.text)
                ns.Tip:AddLine(row.note, r, g, b, true)
            end
            ns.Tip:Show()
        end
    end)
    button:SetScript("OnLeave", function()
        ns.Tip:Hide()
        ns.Motion.Light(button.wash, false)
        if button.row and button.row.icon then
            button.icon:SetVertexColor(unpack(button.row.iconColor or Theme.colors.muted))
        end
    end)
    return button
end

--- Leaves room above and below the list.
---@param top number
---@param bottom number|nil
function List:SetInset(top, bottom)
    local visible = self.rowCount - math.ceil(top / ROW_HEIGHT) - math.ceil((bottom or 0) / ROW_HEIGHT)
    if visible == self.visible and top == self.inset then
        return
    end
    self.visible = visible
    for i, button in ipairs(self.buttons) do
        button:SetPoint("TOPLEFT", 0, -top - (i - 1) * ROW_HEIGHT)
    end
    self.inset, self.insetBottom = top, bottom
    self:ScrollTo(self.offset)
end

---@param text string
---@return number lines  of the list
function List:SpanOf(text)
    self.ruler:SetText(text)
    -- Words break early, so a line holds a little less than its width.
    local lines = math.ceil(self.ruler:GetStringWidth() * 1.08 / self.hintWidth)
    return math.max(1, math.min(MAX_HINT_SPAN, math.ceil((lines * HINT_LINE + 10) / ROW_HEIGHT)))
end

--- Shows rows. Every view keeps its own scroll position.
---@param rows GFListRow[]
---@param view string|nil
function List:SetRows(rows, view)
    if view and view ~= self.view then
        if self.view then
            self.offsets[self.view] = self.offset
        end
        self.view, self.offset = view, self.offsets[view] or 0
    end
    self.rows, self.slots, self.slotOf = rows, {}, {}
    for i, row in ipairs(rows) do
        self.slotOf[i] = #self.slots + 1
        local span = row.isHint and self:SpanOf(row.text) or row.span or 1
        self.slots[#self.slots + 1] = { row = row, span = span }
        for _ = 2, span do
            self.slots[#self.slots + 1] = { span = 0 }
        end
    end
    self:ScrollTo(self.offset)
end

---@param offset number
function List:ScrollTo(offset)
    local highest = math.max(0, #self.slots - self.visible)
    self.offset = math.max(0, math.min(highest, offset))
    self:Refresh()
end

--- Scrolls only if the row is not visible yet.
---@param index number
function List:Reveal(index)
    local slot = self.slotOf[index] or 1
    if slot <= self.offset or slot > self.offset + self.visible then
        self:ScrollTo(slot - math.floor(self.visible / 2))
    end
end

---@param button Button|table
---@param row GFListRow
local function paint(button, row)
    local isTitle, isOpen = row.isGroup or row.isSection, row.isOpen
    local height = row.isDivider and ROW_HEIGHT / 2 or 0
    button.rule:SetShown(isTitle == true or row.isDivider == true)
    button.rule:SetPoint("BOTTOMLEFT", EDGE + (row.indent or 0), height)
    button.rule:SetPoint("BOTTOMRIGHT", -EDGE, height)
    button.gem:SetShown(row.isSource == true)
    button.line:SetShown(row.isSource == true)
    button.icon:SetShown(row.icon ~= nil or row.picture ~= nil)
    local size, crop = row.picture and PICTURE_SIZE or ICON_SIZE, row.picture and PICTURE_CROP or 0
    button.icon:SetSize(size, size)
    button.icon:SetTexCoord(crop, 1 - crop, crop, 1 - crop)
    if row.picture then
        button.icon:SetTexture(row.picture)
        button.icon:SetVertexColor(1, 1, 1)
    elseif row.icon then
        button.icon:SetTexture(Theme.Media(row.icon))
        button.icon:SetVertexColor(unpack(row.iconColor or Theme.colors.muted))
    end
    button.hint:SetShown(row.isHint == true)
    button.label:SetShown(not row.isHint)
    button.hint:SetText(row.isHint and row.text or "")
    button.chevron:SetShown(isOpen ~= nil)
    if isOpen ~= nil then
        button.chevron:SetTexture(Theme.Media(isOpen and "collapse" or "expand"))
    end

    local right = EDGE + (isOpen ~= nil and CHEVRON_SIZE + 8 or 0)
    button.tail:SetText(row.tail or "")
    button.tail:SetTextColor(unpack(row.tailColor or row.isRunning and Theme.colors.accent or Theme.colors.muted))
    button.tail:SetPoint("RIGHT", -right, 0)
    right = right + (row.tail and math.ceil(button.tail:GetStringWidth()) + 10 or 0)
    button.tailIcon:SetShown(row.tailIcon ~= nil)
    if row.tailIcon then
        button.tailIcon:SetPoint("RIGHT", -right, 0)
        button.tailIcon:SetTexture(Theme.Media(row.tailIcon))
        button.tailIcon:SetVertexColor(unpack(row.tailColor or Theme.colors.done))
        right = right + ICON_SIZE + 10
    end

    button.action:SetShown(row.action ~= nil)
    if row.action then
        button.action.icon:SetTexture(Theme.Media(row.action.icon))
        button.action.icon:SetVertexColor(unpack(row.action.color or Theme.colors.muted))
        button.action:SetPoint("RIGHT", -right + 5, 0)
        right = right + ICON_SIZE + 10
    end

    local indent = row.indent or 0
    button.icon:SetPoint("LEFT", EDGE + indent, 0)
    button.badge:SetLevels(row.badge, row.badgeColor)
    button.badge:SetPoint("LEFT", EDGE + indent, 0)
    local left = row.badge and EDGE + button.badge:GetWidth() + 12 or (row.icon or row.picture) and TEXT_LEFT
        or row.isSource and EDGE + GEM_SIZE + GEM_GAP or EDGE
    button.label:ClearAllPoints()
    button.label:SetPoint("LEFT", left + indent, 0)
    if not row.isSource then -- there the line begins where the text ends
        button.label:SetPoint("RIGHT", -right, 0)
    end
    Theme.StyleText(button.label, row.isSection and "small" or row.isSource and "heading" or "body", row.color
        or row.isSection and Theme.colors.muted or row.isRunning and Theme.colors.accent
        or (row.isSelected or row.isHeader or row.isSource) and Theme.colors.bright or Theme.colors.text)
    button.label:SetText(row.label or row.text)
end

function List:Refresh()
    ---@type number|nil
    local selected
    ---@type Frame|table|nil
    local control
    for i = 1, self.rowCount do
        local button = self.buttons[i]
        local slot = i <= self.visible and self.slots[self.offset + i] or nil
        -- A hint that does not fit any more waits for the next scroll step.
        local row = slot and i + slot.span - 1 <= self.visible and slot.row or nil
        if row ~= button.row and not (row and button.row and row.text == button.row.text) then
            ns.Motion.SetLight(button.wash, false)
        end
        button.row = row
        button:SetShown(row ~= nil)
        if row then
            selected = selected or row.isSelected and self.inset + (i - 1) * ROW_HEIGHT or nil
            if row.isSelected then
                ns.Motion.SetLight(button.wash, false)
            end
            paint(button, row)
            if row.control then
                control = row.control
                control:SetPoint("LEFT", self.frame, "TOPLEFT", EDGE, -self.inset - (i - 1 + slot.span / 2) * ROW_HEIGHT)
                control:Show()
            end
        end
    end
    if self.control and self.control ~= control then
        self.control:Hide()
    end
    self.control = control
    local isStill = self.offset ~= self.drawnOffset or self.view ~= self.drawnView or self.inset ~= self.drawnInset
    if self.view ~= self.drawnView then
        ns.Motion.Fade(self.frame, 0, 1)
    end
    self.drawnOffset, self.drawnView, self.drawnInset = self.offset, self.view, self.inset
    self.marker:MoveTo(selected, ROW_HEIGHT, isStill)
    self.bar:Place(self.inset, self.visible * ROW_HEIGHT, #self.slots * ROW_HEIGHT, self.offset * ROW_HEIGHT)
end
