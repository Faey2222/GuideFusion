local _, ns = ...

local L, Theme, Sources, Settings = ns.L, ns.Theme, ns.Sources, ns.Settings
local Floating = ns.Floating

-- Buttons for what the current step needs: quest items to use, people and enemies to
-- target. A frame of its own, because the client locks frames with such buttons in combat,
-- and the step window has to keep changing there.
---@class GFActionBar
---@field frame Frame|table|nil
---@field signature string|nil
local ActionBar = {}
ns.ActionBar = ActionBar

local READ_SECONDS = 0.25
local SIZE, GAP, PER_ROW = 32, 4, 8
local DOCK_GAP = 9 -- above the step window's frame
local ICON_CUT = 0.07
local ATTRIBUTES = { "type", "type1", "item", "spell", "macrotext" }
---@type table<GFActionKind, GFColor>
local COLORS = { use = Theme.colors.text, friend = Theme.kinds.turnin, enemy = Theme.kinds.complete }
---@type table<GFActionKind, string>
local SIGNS = { use = "dot", friend = "talk", enemy = "objective" }

function ActionBar.Create()
    local frame = CreateFrame("Frame", "GuideFusionButtons", UIParent)
    frame:SetFrameStrata("MEDIUM")
    frame:SetSize(SIZE, SIZE)
    ActionBar.frame, ActionBar.buttons = frame, {}
    Floating.Attach(frame, "buttons", { "TOPRIGHT", -160, -180 })
    frame:Hide()
    frame:RegisterEvent("PLAYER_TARGET_CHANGED")
    frame:RegisterEvent("UPDATE_MOUSEOVER_UNIT")
    frame:RegisterEvent("PLAYER_REGEN_DISABLED")
    frame:SetScript("OnEvent", function(_, event)
        if event == "PLAYER_REGEN_DISABLED" then
            Floating.Drop(frame) -- the last moment in which it can still be let go
        else
            ActionBar.UpdatePortraits(event == "PLAYER_TARGET_CHANGED" and "target" or "mouseover")
        end
    end)
    -- Begins later than the step window, so both do not read in the same frame.
    local driver, clock = CreateFrame("Frame"), READ_SECONDS / 3
    driver:SetScript("OnUpdate", function(_, elapsed)
        clock = clock + elapsed
        if clock >= READ_SECONDS then
            clock = 0
            ActionBar.Read()
        end
    end)
    ActionBar.Read()
end

---@param index number
---@return Button|table
function ActionBar.GetButton(index)
    local button = ActionBar.buttons[index]
    if button then
        return button
    end
    button = CreateFrame("Button", "GuideFusionButton" .. index, ActionBar.frame, "SecureActionButtonTemplate")
    button:SetSize(SIZE, SIZE)
    button:SetPoint("BOTTOMLEFT", ((index - 1) % PER_ROW) * (SIZE + GAP), math.floor((index - 1) / PER_ROW) * (SIZE + GAP))
    button:RegisterForClicks("AnyUp", "AnyDown")
    button.edge = Theme.Texture(button, "BACKGROUND", nil, Theme.colors.border)
    button.edge:SetAllPoints()
    button.ground = Theme.Texture(button, "BORDER", nil, Theme.colors.panel)
    button.ground:SetPoint("TOPLEFT", 1, -1)
    button.ground:SetPoint("BOTTOMRIGHT", -1, 1)
    button.icon = button:CreateTexture(nil, "ARTWORK")
    local light = Theme.Texture(button, "HIGHLIGHT", nil, Theme.colors.hover)
    light:SetAllPoints()
    button.cooldown = CreateFrame("Cooldown", nil, button, "CooldownFrameTemplate")
    button.cooldown:SetAllPoints()
    button:SetScript("OnEnter", function()
        local action = button.action
        if action.AddTip then
            -- What an item does only the game's own tooltip can tell.
            GameTooltip:SetOwner(button, "ANCHOR_TOP")
            action.AddTip(GameTooltip)
            GameTooltip:Show()
        else
            ns.Tip:SetOwner(button, "ANCHOR_TOP")
            ns.Tip:SetText(action.name)
            ns.Tip:AddLine(action.kind == "friend" and L.BUTTON_FRIEND or L.BUTTON_ENEMY)
            ns.Tip:Show()
        end
    end)
    button:SetScript("OnLeave", function()
        GameTooltip:Hide()
        ns.Tip:Hide()
    end)
    button:SetScript("PostClick", function(_, mouseButton, isDown)
        if button.action.AfterClick then
            button.action.AfterClick(mouseButton, isDown)
        end
    end)
    Floating.Forward(button, ActionBar.frame)
    ActionBar.buttons[index] = button
    return button
end

--- Sign or picture of a button.
---@param button Button|table
---@param action GFActionButton
local function paint(button, action)
    local icon = button.icon
    icon:ClearAllPoints()
    if action.icon then
        icon:SetPoint("TOPLEFT", 1, -1)
        icon:SetPoint("BOTTOMRIGHT", -1, 1)
        icon:SetTexture(action.icon)
        icon:SetTexCoord(ICON_CUT, 1 - ICON_CUT, ICON_CUT, 1 - ICON_CUT)
        icon:SetVertexColor(1, 1, 1, 1)
        return
    end
    icon:SetPoint("TOPLEFT", 6, -6)
    icon:SetPoint("BOTTOMRIGHT", -6, 6)
    icon:SetTexture(Theme.Media(SIGNS[action.kind]))
    icon:SetTexCoord(0, 1, 0, 1)
    icon:SetVertexColor(unpack(COLORS[action.kind]))
end

---@param actions GFActionButton[]
local function signatureOf(actions)
    local parts = {}
    for _, action in ipairs(actions) do
        parts[#parts + 1] = action.kind .. action.id .. tostring(action.icon)
        for _, name in ipairs(ATTRIBUTES) do
            parts[#parts + 1] = tostring(action.attributes[name])
        end
    end
    return table.concat(parts, "\n")
end

--- Reads the guide addon's buttons. In combat the client allows no change, for nobody.
function ActionBar.Read()
    if not InCombatLockdown() then
        ---@type GFActionButton[]
        local actions = {}
        if Settings.Get("buttons") then
            local lead = Sources.GetActive()
            for _, source in ipairs(Sources.Available()) do
                -- Another addon may have a guide open that the character does not follow.
                for _, action in ipairs((not lead or lead.sourceId == source.id) and source.GetButtons() or {}) do
                    actions[#actions + 1] = action
                end
            end
        end
        local signature = signatureOf(actions)
        if signature ~= ActionBar.signature then
            ActionBar.signature = signature
            ActionBar.Draw(actions)
        end
        Floating.Scale(ActionBar.frame)
        ActionBar.Dock()
    end
    ActionBar.UpdateCooldowns()
end

---@param actions GFActionButton[]
function ActionBar.Draw(actions)
    local frame = ActionBar.frame
    for i, action in ipairs(actions) do
        local button = ActionBar.GetButton(i)
        -- A portrait stays as long as the button means the same one.
        local old = button.action
        if not (old and old.kind == action.kind and old.id == action.id and old.icon == action.icon) then
            paint(button, action)
            button.cooldown:Clear()
            button.start = nil
        end
        button.action = action
        for _, name in ipairs(ATTRIBUTES) do
            button:SetAttribute(name, action.attributes[name])
        end
        button:Show()
    end
    for i = #actions + 1, #ActionBar.buttons do
        ActionBar.buttons[i]:Hide()
    end
    local columns, rows = math.min(#actions, PER_ROW), math.ceil(#actions / PER_ROW)
    frame:SetSize(math.max(1, columns * (SIZE + GAP) - GAP), math.max(1, rows * (SIZE + GAP) - GAP))
    frame:SetShown(#actions > 0)
end

--- Without a place of its own the bar sits on top of the step window. Not anchored to it:
--- the client would then lock that window in combat as well.
function ActionBar.Dock()
    local frame, steps = ActionBar.frame, ns.StepWindow.frame
    if frame.isMoving or Floating.HasPlace(frame) or not (steps and steps:IsShown() and steps:GetLeft()) then
        return
    end
    local ratio = steps:GetEffectiveScale() / frame:GetEffectiveScale()
    local x, y = steps:GetLeft() * ratio, (steps:GetTop() + math.max(ns.GuideTabs.Above(), steps.side:Above())) * ratio + DOCK_GAP
    if frame.dockX ~= x or frame.dockY ~= y then
        frame.dockX, frame.dockY = x, y
        frame:ClearAllPoints()
        frame:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", x, y)
    end
end

function ActionBar.UpdateCooldowns()
    for _, button in ipairs(ActionBar.buttons) do
        local action = button:IsShown() and button.action
        if action and action.GetCooldown then
            local start, duration = action.GetCooldown()
            if not (start and duration) then
                button.cooldown:Clear()
                button.start = nil
            elseif button.start ~= start or button.duration ~= duration then
                button.start, button.duration = start, duration
                button.cooldown:SetCooldown(start, duration)
            end
        end
    end
end

--- The face of whoever a button means, as soon as the character has seen them.
---@param unit string
function ActionBar.UpdatePortraits(unit)
    local name = ns.Plain(UnitName(unit))
    if not name then
        return
    end
    for _, button in ipairs(ActionBar.buttons) do
        local action = button:IsShown() and button.action
        if action and action.kind ~= "use" and action.name == name then
            button.icon:ClearAllPoints()
            button.icon:SetPoint("TOPLEFT", 2, -2)
            button.icon:SetPoint("BOTTOMRIGHT", -2, 2)
            button.icon:SetTexCoord(0, 1, 0, 1)
            button.icon:SetVertexColor(1, 1, 1, 1)
            SetPortraitTexture(button.icon, unit)
        end
    end
end
