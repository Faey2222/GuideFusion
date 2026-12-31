local _, ns = ...

-- Explanations at the mouse in the look of GuideFusion. It understands the same calls as the
-- game's tooltip, so parts that fill one work with both.
---@class GFTip
---@field owner Frame|table|nil
local Tip = {}
ns.Tip = Tip

local PADDING, LINE_GAP, DISTANCE = 11, 4, 8
local MAX_WIDTH = 280
-- Between the two sides of a pair, and above a line that begins something new.
local PAIR_GAP, BLOCK_GAP = 28, 8
local SMALLEST, LARGEST = 0.7, 1.4

---@type Frame|table|nil
local frame
---@type (FontString|table)[]
local lines = {}
local used = 0
---@type string
local side = "ANCHOR_TOP"
---@type table<string, GFColor>
local colors = ns.Theme and ns.Theme.colors

local function create()
    local Theme = ns.Theme
    frame = CreateFrame("Frame", nil, UIParent, "BackdropTemplate")
    frame:SetFrameStrata("TOOLTIP")
    frame:SetClampedToScreen(true)
    frame:EnableMouse(false)
    Theme.Panel(frame, Theme.colors.panel)
    Theme.Shadow(frame)
    frame:SetScript("OnUpdate", function()
        if not (Tip.owner and Tip.owner:IsVisible()) then
            Tip:Hide()
        end
    end)
    frame:Hide()
end

--- What belongs to the step window has the colours of the active guide, like the window. So have the
--- arrow and the signs on the world map, which say so with "belongsToGuide".
---@param owner Frame|table
---@return table<string, GFColor>
local function colorsFor(owner)
    local steps = ns.StepWindow.frame
    local part = owner
    while part do
        if part == steps or part.belongsToGuide then
            return ns.Theme.guide
        end
        part = part:GetParent()
    end
    return ns.Theme.colors
end

---@param owner Frame|table
---@param anchor string  "ANCHOR_TOP", "ANCHOR_BOTTOM", "ANCHOR_LEFT", "ANCHOR_RIGHT" or "ANCHOR_CURSOR"
function Tip:SetOwner(owner, anchor)
    if not frame then
        create()
    end
    self.owner, side, used, self.hasGap = owner, anchor, 0, false
    colors = colorsFor(owner)
    local edge = colors.accent
    frame:SetBackdropColor(unpack(colors.panel))
    frame:SetBackdropBorderColor(edge[1], edge[2], edge[3], 0.35)
end

---@param text string
---@param r number|nil
---@param g number|nil
---@param b number|nil
function Tip:AddLine(text, r, g, b)
    local Theme = ns.Theme
    used = used + 1
    local isBlock = self.hasGap and used > 1
    self.hasGap = false
    local line = lines[used]
    if not line then
        line = Theme.Text(frame, "small", Theme.colors.text)
        line:SetWordWrap(true)
        line:SetSpacing(2)
        lines[used] = line
    end
    local color = r and { r, g, b, 1 } or used == 1 and colors.bright or colors.text
    Theme.StyleText(line, used == 1 and "note" or "small", color)
    line:SetWidth(0) -- otherwise the text would be measured cut off
    line:SetText(text)
    line.isPair, line.isBlock = false, isBlock
end

--- A name at the left and what it is at the right.
---@param name string
---@param value string
---@param color GFColor|nil  of the value, and of the name as well
function Tip:AddPair(name, value, color)
    local Theme = ns.Theme
    self:AddLine(name, unpack(color or colors.muted, 1, 3))
    local line = lines[used]
    line.isPair = true
    line.value = line.value or Theme.Text(frame, "small", Theme.colors.text)
    Theme.StyleText(line.value, "small", color or colors.bright)
    line.value:SetText(value)
end

--- The next line begins something new.
function Tip:AddGap()
    self.hasGap = true
end

---@param text string
function Tip:SetText(text)
    used = 0
    self:AddLine(text)
end

--- Beside the owner, on the other side if the screen ends there.
local function place()
    local owner = Tip.owner
    -- Signs on the world map have the map's scale, so their explanations go by the step window.
    local like = owner.belongsToGuide and ns.StepWindow.frame or owner
    local scale = like:GetEffectiveScale() / UIParent:GetEffectiveScale()
    frame:SetScale(math.max(SMALLEST, math.min(LARGEST, scale)))
    frame:ClearAllPoints()
    if side == "ANCHOR_CURSOR" then
        local x, y = GetCursorPosition()
        local own = frame:GetEffectiveScale()
        frame:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", x / own + DISTANCE, y / own + DISTANCE)
        return
    end
    local at, room = side, (frame:GetWidth() + DISTANCE) * frame:GetEffectiveScale()
    local left, right = owner:GetLeft(), owner:GetRight()
    if left and right then
        local screen = UIParent:GetWidth() * UIParent:GetEffectiveScale()
        local hasLeft = left * owner:GetEffectiveScale() >= room
        local hasRight = screen - right * owner:GetEffectiveScale() >= room
        if at == "ANCHOR_LEFT" and not hasLeft and hasRight then
            at = "ANCHOR_RIGHT"
        elseif at == "ANCHOR_RIGHT" and not hasRight and hasLeft then
            at = "ANCHOR_LEFT"
        end
    end
    if at == "ANCHOR_LEFT" then
        frame:SetPoint("TOPRIGHT", owner, "TOPLEFT", -DISTANCE, 0)
    elseif at == "ANCHOR_RIGHT" then
        frame:SetPoint("TOPLEFT", owner, "TOPRIGHT", DISTANCE, 0)
    elseif at == "ANCHOR_BOTTOM" then
        frame:SetPoint("TOP", owner, "BOTTOM", 0, -DISTANCE)
    else
        frame:SetPoint("BOTTOM", owner, "TOP", 0, DISTANCE)
    end
end

function Tip:Show()
    if used == 0 then
        self:Hide()
        return
    end
    local width, top = 0, PADDING
    for i = 1, used do
        local line = lines[i]
        local own = math.min(MAX_WIDTH, math.ceil(line:GetStringWidth()) + 1)
        width = math.max(width, line.isPair and own + PAIR_GAP + math.ceil(line.value:GetStringWidth()) + 1 or own)
    end
    for i, line in ipairs(lines) do
        line:SetShown(i <= used)
        if line.value then
            line.value:SetShown(i <= used and line.isPair)
        end
        if i <= used then
            top = top + (line.isBlock and BLOCK_GAP or 0)
            if line.isPair then
                line.value:SetPoint("TOPRIGHT", -PADDING, -top)
            end
            line:SetWidth(width)
            line:SetPoint("TOPLEFT", PADDING, -top)
            top = top + math.ceil(line:GetStringHeight()) + LINE_GAP
        end
    end
    frame:SetSize(width + PADDING * 2, top - LINE_GAP + PADDING)
    place()
    local isShown = frame:IsShown()
    frame:Show()
    if not isShown then
        ns.Motion.Fade(frame, 0, 1, ns.Motion.HOVER)
    end
end

function Tip:Hide()
    self.owner = nil
    if frame then
        frame:Hide()
    end
end

---@return boolean
function Tip:IsShown()
    return frame ~= nil and frame:IsShown() == true
end

---@param owner Frame|table
---@return boolean
function Tip:IsOwned(owner)
    return self.owner == owner
end
