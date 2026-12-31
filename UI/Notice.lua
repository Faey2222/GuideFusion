local _, ns = ...

local L, Theme, Motion, Floating, Settings = ns.L, ns.Theme, ns.Motion, ns.Floating, ns.Settings

-- Box on the screen that says what just happened: a new destination, a change of the route, a
-- problem. News are blue, problems red. It can be dragged and remembers its place. A click
-- closes it, and it lies above all windows of the addon.
---@class GFNotice
---@field frame Frame|table|nil
local Notice = {}
ns.Notice = Notice

---@type Frame|table|nil
local toast
local TOAST_WIDTH, PADDING, SIGN, SIGN_GAP, LINE_GAP = 290, 14, 20, 12, 4
local TOAST_SECONDS, TOAST_LEVEL, FADE_SECONDS = 5, 200, 0.4
local ACTION_GAP = 6

local function createToast()
    local frame = CreateFrame("Frame", "GuideFusionToast", UIParent, "BackdropTemplate")
    toast, Notice.frame = frame, frame
    frame:SetFrameStrata("DIALOG") -- the windows are below it
    frame:SetFrameLevel(TOAST_LEVEL)
    frame:SetSize(TOAST_WIDTH, 60)
    Theme.Panel(frame, Theme.colors.background)
    Theme.Shadow(frame)
    -- The frame and its light in both colours, one of them is shown.
    frame.looks = {}
    for tone, colors in pairs({ news = Theme.colors, problem = Theme.alarm }) do
        local facets = Theme.Facets(frame, 48, 0.4, colors)
        facets:SetPoint("TOPLEFT", 1, -1)
        facets:SetPoint("TOPRIGHT", -1, -1)
        frame.looks[tone] = {
            border = Theme.Border(frame, colors, colors == Theme.alarm and "frame-red" or nil), facets = facets, colors = colors,
        }
    end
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
    frame.button = Theme.Button(frame, 100, function()
        local action = frame.action
        frame:Hide()
        if action then
            action()
        end
    end)
    frame.button.SetStyle("secondary")
    -- A drag ends with a click as well, that one must not close it.
    local left, top
    frame:SetScript("OnMouseDown", function() left, top = frame:GetLeft(), frame:GetTop() end)
    frame:SetScript("OnMouseUp", function()
        if frame:GetLeft() == left and frame:GetTop() == top then
            frame:Hide()
        end
    end)
    frame:SetScript("OnHide", function(...)
        frame.action = nil
        Floating.Drop(...)
    end)
    frame:SetScript("OnUpdate", function(_, elapsed)
        -- Whoever points at it is still reading.
        frame.left = frame:IsMouseOver() and math.max(frame.left, TOAST_SECONDS) or frame.left - elapsed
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
---@param text string      a name in large letters, or nothing
---@param note string|nil
---@param isError boolean|nil
---@param actionText string|nil
---@param action fun()|nil
function Notice.Announce(icon, caption, text, note, isError, actionText, action)
    if not toast then
        createToast()
    end
    toast.tone = isError and "problem" or "news"
    for tone, look in pairs(toast.looks) do
        look.border:SetShown(tone == toast.tone)
        look.facets:SetShown(tone == toast.tone)
    end
    local colors = toast.looks[toast.tone].colors
    toast:SetBackdropColor(unpack(colors.background))
    toast:SetBackdropBorderColor(unpack(colors.border))
    toast.sign:SetTexture(Theme.Media(icon))
    toast.sign:SetVertexColor(unpack(colors.accent))
    toast.lines[1]:SetTextColor(unpack(colors.accent))
    -- Without a name the sentence is what matters.
    Theme.StyleText(toast.lines[3], text == "" and "body" or "small", text == "" and colors.text or colors.muted)
    local texts, top = { caption, text, note or "" }, PADDING - 2
    for i, line in ipairs(toast.lines) do
        line:SetText(texts[i])
        line:SetShown(texts[i] ~= "")
        if texts[i] ~= "" then
            line:SetPoint("TOPLEFT", PADDING + SIGN + SIGN_GAP, -top)
            top = top + math.ceil(line:GetStringHeight()) + LINE_GAP
        end
    end
    toast.action = action
    toast.button:SetShown(action ~= nil)
    if action then
        toast.button.SetLabel(actionText or "")
        toast.button:SetPoint("TOPLEFT", PADDING + SIGN + SIGN_GAP, -top - ACTION_GAP)
        top = top + ACTION_GAP + toast.button:GetHeight() + LINE_GAP
    end
    toast:SetHeight(top - LINE_GAP + PADDING - 2)
    toast.left, toast.isFading = TOAST_SECONDS, false
    toast:Show()
    Motion.Fade(toast, 0, 1)
end

--- A sentence about what just happened, maybe with a way back.
---@param icon string
---@param caption string
---@param sentence string
---@param actionText string|nil
---@param action fun()|nil
function Notice.Tell(icon, caption, sentence, actionText, action)
    Notice.Announce(icon, caption, "", sentence, false, actionText, action)
end

--- Keeps the current news on the screen for longer than usual.
---@param seconds number
function Notice.Stay(seconds)
    if toast then
        toast.left = seconds
    end
end

--- Says why something did not work.
---@param sentence string
function Notice.Fail(sentence)
    Settings.PlaySound("notice")
    Notice.Announce("alert", L.NOTICE_PROBLEM, "", sentence, true)
end

--- The way back is over, for example because the editor was closed.
function Notice.Forget()
    if toast and toast.action then
        toast:Hide()
    end
end
