local _, ns = ...

local L, Theme = ns.L, ns.Theme

-- A window of its own above the step window for what runs alongside the current step. It goes wherever the step
-- window goes, and is always as high as its rows, so neither of the two has to be scrolled because of the other. A
-- click on its heading leaves only that, with the number of open tasks.
---@class GFSideBox
---@field frame Frame|table  holds the rows
---@field window Frame|table  the step window
---@field tasks string[]  what is open
---@field side "TOP"|"BOTTOM"|"LEFT"|"RIGHT"|nil  of the step window
local Box = {}
Box.__index = Box
ns.SideBox = Box

local PADDING, HEADING, FOOT, GAP, SIGN = 14, 30, 8, 8, 9
-- The tabs stand beside the step window.
local TABS = 36
-- Where the first row begins.
Box.ABOVE = HEADING

---@param window Frame|table
---@return GFSideBox
function Box.New(window)
    local frame = CreateFrame("Frame", nil, window, "BackdropTemplate")
    local self = setmetatable({ frame = frame, window = window, tasks = {} }, Box)
    Theme.Panel(frame, Theme.guide.background)
    frame.facets = Theme.Facets(frame, HEADING * 2, 0.4, Theme.guide)
    frame.facets:SetPoint("TOPLEFT", 1, -1)
    frame.facets:SetPoint("TOPRIGHT", -1, -1)
    local head = CreateFrame("Button", nil, frame)
    head:SetPoint("TOPLEFT", 1, -1)
    head:SetPoint("BOTTOMRIGHT", frame, "TOPRIGHT", -1, -HEADING)
    head.sign = Theme.Texture(head, "ARTWORK", Theme.Media("collapse"), Theme.guide.muted)
    head.sign:SetSize(SIGN, SIGN)
    head.sign:SetPoint("RIGHT", -PADDING, 0)
    head.count = Theme.Text(head, "small", Theme.guide.muted)
    head.count:SetPoint("RIGHT", head.sign, "LEFT", -GAP, 0)
    frame.head, frame.heading = head, Theme.Text(head, "small", Theme.guide.accent)
    frame.heading:SetPoint("LEFT", PADDING - 1, 0)
    frame.heading:SetText(L.ALONGSIDE)
    head:SetScript("OnEnter", function()
        head.sign:SetVertexColor(unpack(Theme.guide.accent))
        ns.Tip:SetOwner(head, "ANCHOR_LEFT")
        ns.Tip:SetText(L.ALONGSIDE)
        for _, text in ipairs(Box.IsClosed() and self.tasks or {}) do
            ns.Tip:AddLine(text, unpack(Theme.guide.text))
        end
        ns.Tip:AddLine(Box.IsClosed() and L.ALONGSIDE_SHOW or L.ALONGSIDE_CLOSE, unpack(Theme.guide.accent))
        ns.Tip:Show()
    end)
    head:SetScript("OnLeave", function()
        head.sign:SetVertexColor(unpack(Theme.guide.muted))
        ns.Tip:Hide()
    end)
    head:SetScript("OnClick", function()
        ns.Tip:Hide()
        local isClosed = not Box.IsClosed()
        GuideFusionDB.sideClosed = GuideFusionDB.sideClosed or {}
        GuideFusionDB.sideClosed[ns.Settings.Get("trackerView")] = isClosed
        ns.Settings.PlaySound("switch")
        ns.StepWindow.signature = nil
        ns.StepWindow.Read()
    end)
    head:SetScript("OnMouseUp", function(_, button) ns.StepWindow.OnMouseUp(button) end)
    ns.Floating.Forward(head, window)
    frame.border = Theme.Border(frame, Theme.guide)
    ns.Floating.Forward(frame, window)
    frame:SetScript("OnMouseUp", function(_, button) ns.StepWindow.OnMouseUp(button) end)
    frame:Hide()
    return self
end

--- Whether there is nothing but the heading. Each view remembers what the player wants; until then the compact one
--- begins closed.
---@return boolean
function Box.IsClosed()
    local view = ns.Settings.Get("trackerView")
    local chosen = GuideFusionDB.sideClosed and GuideFusionDB.sideClosed[view]
    if chosen == nil then
        return view == "compact"
    end
    return chosen
end

---@param width number
---@param bottom number   where the last row ends
---@param tasks string[]  what is open
function Box:Show(width, bottom, tasks)
    local isClosed, head = Box.IsClosed(), self.frame.head
    self.tasks = tasks
    head.sign:SetTexture(Theme.Media(isClosed and "expand" or "collapse"))
    Theme.StyleText(head.count, "small", Theme.guide.muted, Theme.StepTextScale())
    head.count:SetText(L.ALONGSIDE_OPEN:format(#tasks))
    Theme.StyleText(self.frame.heading, "small", Theme.guide.accent, Theme.StepTextScale())
    self.frame:SetSize(width, isClosed and HEADING or bottom + FOOT)
    self.frame:Show()
end

function Box:Hide()
    self.frame:Hide()
end

--- Above the step window; where the screen ends below it, or else beside it.
function Box:Place()
    local frame, window = self.frame, self.window
    local top, bottom, right = window:GetTop(), window:GetBottom(), window:GetRight()
    if not (frame:IsShown() and top and bottom and right) then
        return
    end
    local ratio = UIParent:GetEffectiveScale() / window:GetEffectiveScale()
    local height, room = frame:GetHeight() + GAP, frame:GetWidth() + TABS
    local side = top + height <= UIParent:GetHeight() * ratio and "TOP" or bottom >= height and "BOTTOM"
        or right + room <= UIParent:GetWidth() * ratio and "RIGHT" or "LEFT"
    if side == self.side then
        return
    end
    self.side = side
    frame:ClearAllPoints()
    if side == "TOP" then
        frame:SetPoint("BOTTOMLEFT", window, "TOPLEFT", 0, GAP)
    elseif side == "BOTTOM" then
        frame:SetPoint("TOPLEFT", window, "BOTTOMLEFT", 0, -GAP)
    elseif side == "RIGHT" then
        frame:SetPoint("TOPLEFT", window, "TOPRIGHT", TABS, 0)
    else
        frame:SetPoint("TOPRIGHT", window, "TOPLEFT", -TABS, 0)
    end
end

--- How far it rises above the step window.
---@return number
function Box:Above()
    return self.frame:IsShown() and self.side == "TOP" and self.frame:GetHeight() + GAP or 0
end

---@param alpha number
function Box:SetAlpha(alpha)
    local frame, ground, edge = self.frame, Theme.guide.background, Theme.guide.border
    frame:SetBackdropColor(ground[1], ground[2], ground[3], alpha)
    frame:SetBackdropBorderColor(edge[1], edge[2], edge[3], edge[4] * alpha)
    frame.facets:SetAlpha(alpha)
    frame.border:SetAlpha(alpha)
end
