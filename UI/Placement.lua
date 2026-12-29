local _, ns = ...

local L, Theme = ns.L, ns.Theme

-- Position and size of the window. It keeps its proportions, everything grows with it.
---@class GFPlacement
local Placement = {}
ns.Placement = Placement

local SMALLEST, LARGEST = 0.5, 1.6
local WHEEL_STEP = 0.05
local GRIP_SIZE = 18
local SCREEN_SHARE = 0.95
-- Changes when the window gets another shape.
local LAYOUT = 2

---@type Frame|table|nil
local window

--- Ctrl and the mouse wheel change the size, wherever the mouse is over the window.
---@param delta number
---@return boolean isHandled
function Placement.OnWheel(delta)
    if not (window and IsControlKeyDown()) then
        return false
    end
    Placement.SetScale(window, window:GetScale() + delta * WHEEL_STEP)
    return true
end

---@param frame Frame|table
local function store(frame)
    local point, _, relative, x, y = frame:GetPoint()
    GuideFusionDB.position = { point, relative, x, y }
    GuideFusionDB.scale = frame:GetScale()
end

local function startMoving()
    window:StartMoving()
end

local function stopMoving()
    window:StopMovingOrSizing()
    store(window)
end

--- Lets the window be dragged by one of its parts that needs the mouse itself.
---@param part Frame|table
function Placement.Forward(part)
    part:EnableMouse(true)
    part:RegisterForDrag("LeftButton")
    part:SetScript("OnDragStart", startMoving)
    part:SetScript("OnDragStop", stopMoving)
end

--- Holds the window at its upper left corner, so it grows to the lower right.
---@param frame Frame|table
local function pinCorner(frame)
    local left, top = frame:GetLeft(), frame:GetTop()
    if left and top then
        frame:ClearAllPoints()
        frame:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", left, top)
    end
end

--- Largest scale at which a window is completely on the screen.
---@param width number
---@param height number
---@return number
function Placement.Fitting(width, height)
    local screenWidth, screenHeight = UIParent:GetWidth(), UIParent:GetHeight()
    if screenWidth <= 0 or screenHeight <= 0 then
        return LARGEST
    end
    return math.max(SMALLEST, SCREEN_SHARE * math.min(screenWidth / width, screenHeight / height))
end

---@param scale number
---@return number
function Placement.Clamp(scale)
    return math.max(SMALLEST, math.min(LARGEST, scale))
end

---@param frame Frame|table
---@param scale number
function Placement.SetScale(frame, scale)
    pinCorner(frame)
    local old = frame:GetScale()
    scale = Placement.Clamp(scale)
    local point, relativeTo, relative, x, y = frame:GetPoint()
    frame:SetScale(scale)
    if point == "TOPLEFT" then
        -- Offsets count in the window's own scale.
        frame:SetPoint(point, relativeTo, relative, x * old / scale, y * old / scale)
    end
    store(frame)
end

--- Changes the width without moving the right edge, where the map is.
---@param frame Frame|table
---@param width number
function Placement.SetWidth(frame, width)
    pinCorner(frame)
    local point, relativeTo, relative, x, y = frame:GetPoint()
    if point == "TOPLEFT" then
        frame:SetPoint(point, relativeTo, relative, x + frame:GetWidth() - width, y)
    end
    frame:SetWidth(width)
    store(frame)
end

--- Makes a window movable and scalable and puts it where it was.
---@param frame Frame|table
---@param width number   of its largest form
---@param height number
function Placement.Attach(frame, width, height)
    if GuideFusionDB.layout ~= LAYOUT then
        -- The window has another shape than the one that was placed.
        GuideFusionDB.layout, GuideFusionDB.position = LAYOUT, nil
    end
    window = frame
    frame:SetClampedToScreen(true)
    frame:SetMovable(true)
    frame:EnableMouse(true)
    frame:RegisterForDrag("LeftButton")
    frame:SetScale(math.min(Placement.Clamp(GuideFusionDB.scale or 1), Placement.Fitting(width, height)))
    local position = GuideFusionDB.position
    if position then
        frame:SetPoint(position[1], UIParent, position[2], position[3], position[4])
    else
        frame:SetPoint("CENTER")
    end
    frame:SetScript("OnDragStart", startMoving)
    frame:SetScript("OnDragStop", stopMoving)
    frame:EnableMouseWheel(true)
    frame:SetScript("OnMouseWheel", function(_, delta) Placement.OnWheel(delta) end)

    local grip = Theme.GlyphButton(frame, GRIP_SIZE, "grip", nil, function(tooltip)
        tooltip:SetText(L.RESIZE)
        local r, g, b = unpack(Theme.colors.text)
        tooltip:AddLine(L.RESIZE_HINT, r, g, b, true)
    end)
    grip:SetPoint("BOTTOMRIGHT", -2, 2)
    grip:SetFrameLevel(frame:GetFrameLevel() + 40)
    grip.icon:SetVertexColor(unpack(Theme.colors.muted))
    ---@type number|nil, number|nil
    local startScale, startSpan

    --- Width from the window's left edge to the mouse, in screen pixels.
    ---@return number
    local function span()
        return GetCursorPosition() - frame:GetLeft() * frame:GetEffectiveScale()
    end
    grip:SetScript("OnMouseDown", function(_, button)
        if button == "RightButton" then
            Placement.SetScale(frame, 1)
        else
            pinCorner(frame)
            startScale, startSpan = frame:GetScale(), math.max(1, span())
        end
    end)
    grip:SetScript("OnMouseUp", function() startScale = nil end)
    grip:SetScript("OnHide", function() startScale = nil end)
    grip:SetScript("OnUpdate", function()
        if startScale then
            Placement.SetScale(frame, startScale * span() / startSpan)
        end
    end)
end
