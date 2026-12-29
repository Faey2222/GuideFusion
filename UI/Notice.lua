local _, ns = ...

local Theme, Motion, Floating = ns.Theme, ns.Motion, ns.Floating

-- Strip at the upper edge of the map that says what just happened, for a few seconds.
---@class GFNotice
---@field frame Frame|table
local Notice = {}
Notice.__index = Notice
ns.Notice = Notice

local HEIGHT, SHOWN_SECONDS, FADE_SECONDS = 26, 6, 0.4

---@param parent Frame|table
---@param width number
---@return GFNotice
function Notice.New(parent, width)
    local self = setmetatable({ left = 0 }, Notice)
    local frame = CreateFrame("Frame", nil, parent, "BackdropTemplate")
    self.frame = frame
    frame:SetSize(width, HEIGHT)
    Theme.Panel(frame, Theme.colors.panel)
    self.bar = Theme.Texture(frame, "ARTWORK", nil, Theme.colors.accent)
    self.bar:SetPoint("TOPLEFT")
    self.bar:SetPoint("BOTTOMLEFT")
    self.bar:SetWidth(2)
    self.text = Theme.Text(frame, "body", Theme.colors.bright)
    self.text:SetPoint("LEFT", 10, 0)
    self.button = Theme.GlyphButton(frame, HEIGHT, nil, function()
        local action = self.action
        self:Hide()
        if action then
            action()
        end
    end)
    self.button.label:SetTextColor(unpack(Theme.colors.accent))
    self.button:SetPoint("RIGHT", -2, 0)
    self.text:SetPoint("RIGHT", self.button, "LEFT", -8, 0)
    frame:SetScript("OnUpdate", function(_, elapsed)
        self.left = self.left - elapsed
        if self.left <= 0 then
            self:Hide()
        else
            frame:SetAlpha(math.min(1, self.left / FADE_SECONDS))
        end
    end)
    frame:Hide()
    return self
end

---@param text string
---@param isError boolean|nil
---@param actionText string|nil
---@param action fun()|nil
function Notice:Show(text, isError, actionText, action)
    self.left, self.action = SHOWN_SECONDS, action
    self.text:SetText(text)
    self.bar:SetVertexColor(unpack(isError and Theme.kinds.complete or Theme.colors.accent))
    self.button.label:SetText(actionText or "")
    self.button:SetWidth(action and math.ceil(self.button.label:GetStringWidth()) + 20 or 1)
    self.button:SetShown(action ~= nil)
    self.frame:SetAlpha(1)
    self.frame:Show()
end

function Notice:Hide()
    self.action = nil
    self.frame:Hide()
end

-- Box on the screen for news from outside the window, such as a new destination. It can be
-- dragged and remembers its place. A click closes it.
---@type Frame|table|nil
local toast
local TOAST_WIDTH, PADDING, SIGN, SIGN_GAP, LINE_GAP = 290, 14, 20, 12, 4
local TOAST_SECONDS = 5

local function createToast()
    local frame = CreateFrame("Frame", "GuideFusionToast", UIParent, "BackdropTemplate")
    toast = frame
    frame:SetFrameStrata("HIGH")
    frame:SetSize(TOAST_WIDTH, 60)
    Theme.Panel(frame, Theme.colors.background)
    Theme.Shadow(frame)
    Theme.Border(frame)
    local facets = Theme.Facets(frame, 48, 0.4)
    facets:SetPoint("TOPLEFT", 1, -1)
    facets:SetPoint("TOPRIGHT", -1, -1)
    frame.growsDown = true
    Floating.Attach(frame, "toast", { "TOP", 0, -130 })
    frame.sign = Theme.Texture(frame, "ARTWORK", nil, Theme.colors.accent)
    frame.sign:SetSize(SIGN, SIGN)
    frame.sign:SetPoint("LEFT", PADDING, 0)
    frame.lines = {
        Theme.Text(frame, "small", Theme.colors.accent), Theme.Text(frame, "heading", Theme.colors.bright),
        Theme.Text(frame, "small", Theme.colors.muted),
    }
    for _, line in ipairs(frame.lines) do
        line:SetWidth(TOAST_WIDTH - PADDING * 2 - SIGN - SIGN_GAP)
        line:SetWordWrap(true)
    end
    -- A drag ends with a click as well, that one must not close it.
    local left, top
    frame:SetScript("OnMouseDown", function() left, top = frame:GetLeft(), frame:GetTop() end)
    frame:SetScript("OnMouseUp", function()
        if frame:GetLeft() == left and frame:GetTop() == top then
            frame:Hide()
        end
    end)
    frame:SetScript("OnHide", Floating.Drop)
    frame:SetScript("OnUpdate", function(_, elapsed)
        -- Whoever points at it is still reading.
        frame.left = frame:IsMouseOver() and TOAST_SECONDS or frame.left - elapsed
        if frame.left <= 0 then
            frame:Hide()
        elseif frame.left < FADE_SECONDS then
            frame:SetAlpha(frame.left / FADE_SECONDS)
            frame.isFading = true
        elseif frame.isFading then
            frame.isFading = false
            frame:SetAlpha(1)
        end
    end)
    frame:Hide()
end

---@param icon string  Media name
---@param caption string
---@param text string
---@param note string|nil
---@param isError boolean|nil
function Notice.Announce(icon, caption, text, note, isError)
    if not toast then
        createToast()
    end
    local color = isError and Theme.kinds.complete or Theme.colors.accent
    toast.sign:SetTexture(Theme.Media(icon))
    toast.sign:SetVertexColor(unpack(color))
    toast.lines[1]:SetTextColor(unpack(color))
    local texts, top = { caption, text, note or "" }, PADDING - 2
    for i, line in ipairs(toast.lines) do
        line:SetText(texts[i])
        line:SetShown(texts[i] ~= "")
        if texts[i] ~= "" then
            line:SetPoint("TOPLEFT", PADDING + SIGN + SIGN_GAP, -top)
            top = top + math.ceil(line:GetStringHeight()) + LINE_GAP
        end
    end
    toast:SetHeight(top - LINE_GAP + PADDING - 2)
    toast.left, toast.isFading = TOAST_SECONDS, false
    toast:Show()
    Motion.Fade(toast, 0, 1)
end
