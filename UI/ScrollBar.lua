local _, ns = ...

local Theme = ns.Theme

-- Slim bar with a grip that is easier to hit than it looks.
---@class GFScrollBar
---@field frame Button|table
---@field range number  pixels the grip can move
---@field share number  0 at the top, 1 at the end
local Bar = {}
Bar.__index = Bar
ns.ScrollBar = Bar

local WIDTH, GRIP_WIDTH, SMALLEST = 4, 12, 24
local IDLE_ALPHA = 0.6

---@param parent Frame|table
---@param onScroll fun(share: number)
---@param colors table<string, GFColor>|nil
---@return GFScrollBar
function Bar.New(parent, onScroll, colors)
    colors = colors or Theme.colors
    local self = setmetatable({ range = 0, share = 0 }, Bar)
    local frame = CreateFrame("Button", nil, parent)
    self.frame = frame
    frame:SetFrameLevel(parent:GetFrameLevel() + 12)
    frame:SetWidth(GRIP_WIDTH)
    local texture = Theme.Texture(frame, "ARTWORK", nil, colors.muted)
    texture:SetPoint("TOPRIGHT")
    texture:SetPoint("BOTTOMRIGHT")
    texture:SetWidth(WIDTH)

    ---@type number|nil, number|nil
    local startY, startShare
    ---@param isLit boolean
    local function paint(isLit)
        local r, g, b = unpack(isLit and colors.accent or colors.muted)
        texture:SetVertexColor(r, g, b, isLit and 1 or IDLE_ALPHA)
    end
    paint(false)
    frame:SetScript("OnEnter", function() paint(true) end)
    frame:SetScript("OnLeave", function() paint(startY ~= nil) end)
    frame:SetScript("OnMouseDown", function()
        local _, y = GetCursorPosition()
        startY, startShare = y, self.share
    end)
    local function release()
        startY = nil
        paint(false)
    end
    frame:SetScript("OnMouseUp", release)
    frame:SetScript("OnHide", release)
    frame:SetScript("OnUpdate", function()
        if startY and self.range > 0 then
            local _, y = GetCursorPosition()
            local moved = (startY - y) / frame:GetEffectiveScale() / self.range
            onScroll(math.max(0, math.min(1, startShare + moved)))
        end
    end)
    frame:Hide()
    return self
end

---@param top number      distance from the parent's upper edge
---@param height number   of the visible part
---@param content number  height of everything
---@param offset number   how far it is scrolled, in the same unit as `content`
function Bar:Place(top, height, content, offset)
    local isScrollable = content > height
    if isScrollable then
        local size = math.max(SMALLEST, height * height / content)
        self.range = height - size
        self.share = math.max(0, math.min(1, offset / (content - height)))
        self.frame:SetHeight(size)
        self.frame:ClearAllPoints()
        self.frame:SetPoint("TOPRIGHT", 0, -top - self.range * self.share)
    end
    self.frame:SetShown(isScrollable)
end
