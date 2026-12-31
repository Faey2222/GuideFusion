local _, ns = ...

local Theme, Motion = ns.Theme, ns.Motion

-- Menu at the mouse. Lines part what does not belong together, and further menus open
-- beside their row as soon as the mouse rests on it. A click elsewhere closes everything.
---@class GFMenu
---@field frame Frame|table
---@field shade Button|table      covers the screen, shared by a menu and those beside it
---@field root GFMenu             the menu at the mouse
---@field parent GFMenu|nil
---@field child GFMenu|nil
---@field openButton Button|table|nil  its row has the menu beside it
---@field rows GFMenuRow[]        as given
---@field items GFMenuRow[]       with the lines in between
---@field opensLeft boolean
local Menu = {}
Menu.__index = Menu
ns.Menu = Menu

---@class GFMenuRow
---@field text string|nil
---@field color GFColor|nil
---@field icon string|nil        Media name
---@field badge string|nil       small sign before the text
---@field badgeColor GFColor|nil
---@field isDone boolean|nil     a tick at the right edge
---@field isRule boolean|nil     only a line
---@field onClick fun()|nil      without this and a submenu: a heading
---@field submenu nil|fun(): GFMenuRow[], number|nil  rows of the menu beside it, and the one that shall be in sight

local ROW_HEIGHT, RULE_HEIGHT, INSET, EDGE, MIN_WIDTH = 24, 11, 12, 4, 140
-- Longer menus scroll.
local MAX_HEIGHT = 18 * ROW_HEIGHT
local ICON, ICON_ROOM, BADGE_GAP, ARROW, ARROW_ROOM = 13, 20, 8, 9, 20
-- Long enough to cross other rows on the way into the menu beside.
local REST_SECONDS = 0.16

---@param item GFMenuRow
---@return number
local function heightOf(item)
    return item.isRule and RULE_HEIGHT or ROW_HEIGHT
end

---@param item GFMenuRow
---@return boolean
local function isHeading(item)
    return not (item.isRule or item.onClick or item.submenu)
end

---@param shade Button|table
---@param parent GFMenu|nil
---@return GFMenu
local function build(shade, parent)
    local self = setmetatable({ rows = {}, items = {}, buttons = {}, offset = 0, opensLeft = false }, Menu)
    self.shade, self.parent, self.root = shade, parent, parent and parent.root or self
    local frame = CreateFrame("Frame", nil, parent and parent.frame or shade, "BackdropTemplate")
    if parent then
        frame:SetFrameLevel(parent.frame:GetFrameLevel() + 30)
    end
    frame:SetClampedToScreen(true)
    frame:EnableMouse(true)
    Theme.Panel(frame, Theme.colors.panel)
    Theme.Shadow(frame)
    self.frame = frame
    frame:EnableMouseWheel(true)
    frame:SetScript("OnMouseWheel", function(_, delta) self:ScrollTo(self.offset - delta * 3) end)
    self.bar = ns.ScrollBar.New(frame, function(share)
        self:ScrollTo(math.floor(share * self:LastOffset() + 0.5))
    end)
    return self
end

---@param parent Frame|table  the menu disappears with it
---@return GFMenu
function Menu.New(parent)
    local shade = CreateFrame("Button", nil, parent)
    shade:SetFrameStrata("DIALOG")
    shade:SetAllPoints(UIParent)
    shade:RegisterForClicks("AnyUp")
    shade:SetScript("OnClick", function() shade:Hide() end)
    -- Also when only the window is closed, otherwise the menu would come back with it.
    shade:SetScript("OnHide", function() shade:Hide() end)
    shade:Hide()
    return build(shade, nil)
end

---@param index number
---@return Button|table
function Menu:GetButton(index)
    local button = self.buttons[index]
    if not button then
        button = CreateFrame("Button", nil, self.frame)
        button.wash = Theme.Texture(button, "BACKGROUND", Theme.Media("fade"), Theme.colors.hover)
        button.wash:SetAllPoints()
        button.wash:Hide()
        button.label = Theme.Text(button, "body", Theme.colors.text)
        button.icon = Theme.Texture(button, "ARTWORK", nil, Theme.colors.muted)
        button.icon:SetSize(ICON, ICON)
        button.icon:SetPoint("LEFT", INSET, 0)
        button.badge = Theme.Badge(button)
        button.badge:SetPoint("LEFT", INSET, 0)
        button.arrow = Theme.Texture(button, "ARTWORK", Theme.Media("expand"), Theme.colors.muted)
        button.arrow:SetSize(ARROW, ARROW)
        button.arrow:SetPoint("RIGHT", -INSET + 2, 0)
        button.tick = Theme.Texture(button, "ARTWORK", Theme.Media("done"), Theme.colors.done)
        button.tick:SetSize(ICON, ICON)
        button.rule = Theme.Rule(button)
        button.rule:SetPoint("LEFT", INSET, 0)
        button.rule:SetPoint("RIGHT", -INSET, 0)
        button:SetScript("OnEnter", function()
            self.hovered = button
            Motion.Light(button.wash, button.item.onClick ~= nil or button.item.submenu ~= nil)
            self:Rest(button)
        end)
        button:SetScript("OnLeave", function()
            self.hovered = nil
            Motion.Light(button.wash, button == self.openButton)
        end)
        button:SetScript("OnClick", function()
            local item = button.item
            if item.submenu then
                self:OpenBeside(button)
            elseif item.onClick then
                self:Hide()
                ns.Settings.PlaySound("switch")
                item.onClick()
            end
        end)
        self.buttons[index] = button
    end
    return button
end

--- Waits whether the mouse stays on a row, then opens its menu or closes that of another.
---@param button Button|table
function Menu:Rest(button)
    local item = button.item
    C_Timer.After(REST_SECONDS, function()
        if self.hovered ~= button or button.item ~= item or not self.shade:IsShown() then
            return
        end
        if item.submenu then
            self:OpenBeside(button)
        else
            self:CloseBeside()
        end
    end)
end

---@param button Button|table
function Menu:OpenBeside(button)
    if self.openButton == button then
        return
    end
    self:CloseBeside()
    local rows, first = button.item.submenu()
    self.child = self.child or build(self.shade, self)
    self.openButton = button
    Motion.SetLight(button.wash, true)
    local child = self.child
    child:Fill(rows, first)
    -- To the right if there is room, and on in the same direction from there.
    local scale, screen = self.frame:GetEffectiveScale(), UIParent:GetEffectiveScale()
    local width = child.frame:GetWidth()
    local fitsRight = ((self.frame:GetRight() or 0) + width) * scale <= UIParent:GetWidth() * screen
    local fitsLeft = (self.frame:GetLeft() or 0) - width >= 0
    child.opensLeft = self.opensLeft and fitsLeft or not fitsRight
    child.frame:ClearAllPoints()
    if child.opensLeft then
        child.frame:SetPoint("TOPRIGHT", button, "TOPLEFT", -1, EDGE)
    else
        child.frame:SetPoint("TOPLEFT", button, "TOPRIGHT", 1, EDGE)
    end
    child.frame:Show()
    Motion.Fade(child.frame, 0, 1, Motion.HOVER)
end

function Menu:CloseBeside()
    if not self.openButton then
        return
    end
    Motion.SetLight(self.openButton.wash, self.openButton == self.hovered)
    self.openButton = nil
    self.child.hovered = nil
    self.child:CloseBeside()
    self.child.frame:Hide()
end

--- The offset at which the last row stands at the lower end.
---@return number
function Menu:LastOffset()
    local height = 0
    for i = #self.items, 1, -1 do
        height = height + heightOf(self.items[i])
        if height > MAX_HEIGHT then
            return i
        end
    end
    return 0
end

---@param button Button|table
---@param item GFMenuRow
local function dress(button, item)
    button.item = item
    button.rule:SetShown(item.isRule == true)
    button.label:SetShown(not item.isRule)
    button.arrow:SetShown(item.submenu ~= nil)
    button.tick:SetShown(item.isDone == true)
    button.tick:SetPoint("RIGHT", -INSET + 2 - (item.submenu and ARROW_ROOM - 4 or 0), 0)
    button.icon:SetShown(item.icon ~= nil)
    if item.icon then
        button.icon:SetTexture(Theme.Media(item.icon))
        button.icon:SetVertexColor(unpack(item.color or Theme.colors.muted))
    end
    button.badge:SetLevels(item.badge, item.badgeColor)
    button.label:ClearAllPoints()
    button.label:SetPoint("LEFT", INSET + (item.icon and ICON_ROOM or item.badge and button.badge:GetWidth() + BADGE_GAP or 0), 0)
    Theme.StyleText(button.label, isHeading(item) and not item.color and "small" or "body",
        item.color or isHeading(item) and Theme.colors.muted or Theme.colors.text)
    button.label:SetText(item.text or "")
    Motion.SetLight(button.wash, false)
    button:EnableMouse(not item.isRule)
    button:Show()
end

--- Fills the visible rows.
---@param offset number  items above the visible part
function Menu:ScrollTo(offset)
    self:CloseBeside()
    self.offset = math.max(0, math.min(self:LastOffset(), offset))
    local used, height, above, content = 0, 0, 0, 0
    for i, item in ipairs(self.items) do
        local room = heightOf(item)
        content = content + room
        if i <= self.offset then
            above = above + room
        elseif used == i - 1 - self.offset and height + room <= MAX_HEIGHT then
            used = used + 1
            local button = self:GetButton(used)
            button:SetPoint("TOPLEFT", 1, -EDGE - height)
            button:SetSize(self.width - 2, room)
            dress(button, item)
            height = height + room
        end
    end
    for i = used + 1, #self.buttons do
        self.buttons[i]:Hide()
    end
    self.bar:Place(EDGE, math.min(MAX_HEIGHT, content), content, above)
end

---@param rows GFMenuRow[]
---@param first number|nil  row that shall be in sight
function Menu:Fill(rows, first)
    self.rows, self.items = rows, {}
    local width, height, target = MIN_WIDTH, 0, nil
    local ruler, badge = self:GetButton(1).label, self:GetButton(1).badge
    Theme.StyleText(ruler, "body", Theme.colors.text)
    for i, row in ipairs(rows) do
        -- A heading begins something new.
        local before = rows[i - 1]
        if before and isHeading(row) and not isHeading(before) and not before.isRule then
            self.items[#self.items + 1] = { isRule = true }
            height = height + RULE_HEIGHT
        end
        self.items[#self.items + 1] = row
        height = height + heightOf(row)
        target = i == first and #self.items or target
        if row.text then
            ruler:SetText(row.text)
            width = math.max(width, math.ceil(ruler:GetStringWidth()) + INSET * 2 + (row.submenu and ARROW_ROOM or 0)
                + (row.isDone and ICON_ROOM or 0)
                + (row.icon and ICON_ROOM or row.badge and badge:GetWidth() + BADGE_GAP or 0))
        end
    end
    self.width = width
    self.frame:SetSize(width, math.min(MAX_HEIGHT, height) + EDGE * 2)
    self:ScrollTo(target and target - math.floor(MAX_HEIGHT / ROW_HEIGHT / 2) or 0)
end

---@param rows GFMenuRow[]
---@param first number|nil  row that shall be in sight
function Menu:Show(rows, first)
    self:CloseBeside()
    self.hovered = nil
    self:Fill(rows, first)
    ns.Tip:Hide()
    self.shade:Show()
    Motion.Fade(self.frame, 0, 1, Motion.HOVER)
    local x, y = GetCursorPosition()
    local scale = self.frame:GetEffectiveScale()
    self.frame:ClearAllPoints()
    self.frame:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", x / scale, y / scale)
end

--- Closes this menu and all that belong to it.
function Menu:Hide()
    self.shade:Hide()
end
