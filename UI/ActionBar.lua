local _, ns = ...

local L, Theme, Sources, Settings = ns.L, ns.Theme, ns.Sources, ns.Settings
local Floating = ns.Floating

-- Buttons for what the current step needs, in two bars with a place each: items to use below the arrow, people and
-- enemies to target on the step window. Frames of their own, because the client locks frames with such buttons in
-- combat, and the step window has to keep changing there.
---@class GFActionBar
---@field frame Frame|table
---@field key "useButtons"|"buttons"  its settings and its place
---@field prefix string  of the names of its buttons
---@field size number
---@field edge number  width of the border
---@field buttons (Button|table)[]
---@field signature string|nil
---@field label FontString|table|nil
---@field isLit boolean|nil
local Bar = {}
Bar.__index = Bar

---@class GFActionBars
---@field use GFActionBar
---@field target GFActionBar
local ActionBar = {}
ns.ActionBar = ActionBar

local READ_SECONDS = 0.25
local USE_SIZE, TARGET_SIZE, GAP, PER_ROW = 46, 32, 4, 8
local DOCK_GAP = 9 -- above the step window's frame
local ARROW_TEXTS = 50 -- below the arrow, so much is taken by its two lines
local ICON_CUT = 0.07
-- An item lights up this close to the place where it is needed.
local NEAR_YARDS = 20
local PULSE_SECONDS = 1.6
local ATTRIBUTES = { "type", "type1", "item", "spell", "macrotext" }
---@type table<GFActionKind, GFColor>
local COLORS = { use = Theme.colors.accent, friend = Theme.kinds.turnin, enemy = Theme.kinds.complete }
---@type table<GFActionKind, string>
local SIGNS = { use = "dot", friend = "talk", enemy = "objective" }

---@param name string
---@param key "useButtons"|"buttons"
---@param prefix string
---@param size number
---@param edge number
---@param default { [1]: string, [2]: number, [3]: number }
---@return GFActionBar
local function newBar(name, key, prefix, size, edge, default)
    local frame = CreateFrame("Frame", name, UIParent)
    frame:SetFrameStrata("MEDIUM")
    frame:SetSize(size, size)
    Floating.Attach(frame, key, default)
    frame:Hide()
    return setmetatable({ frame = frame, key = key, prefix = prefix, size = size, edge = edge, buttons = {} }, Bar)
end

function ActionBar.Create()
    local stored = GuideFusionDB.settings
    if stored and stored.buttons == false and stored.useButtons == nil then
        stored.useButtons = false -- there was one switch for both
    end
    local use = newBar("GuideFusionUseButtons", "useButtons", "GuideFusionUse", USE_SIZE, 2, { "TOP", 0, -250 })
    use.label = Theme.Text(use.frame, "body", Theme.colors.accent)
    use.label:SetPoint("TOP", use.frame, "BOTTOM", 0, -4)
    use.label:SetShadowColor(0, 0, 0, 1)
    use.label:SetShadowOffset(1, -1)
    use.label:SetText(L.BUTTON_USE)
    local target = newBar("GuideFusionButtons", "buttons", "GuideFusionButton", TARGET_SIZE, 1, { "TOPRIGHT", -160, -180 })
    ActionBar.use, ActionBar.target = use, target
    local events = CreateFrame("Frame")
    events:RegisterEvent("PLAYER_TARGET_CHANGED")
    events:RegisterEvent("UPDATE_MOUSEOVER_UNIT")
    events:RegisterEvent("PLAYER_REGEN_DISABLED")
    events:SetScript("OnEvent", function(_, event)
        if event == "PLAYER_REGEN_DISABLED" then
            Floating.Drop(use.frame) -- the last moment in which they can still be let go
            Floating.Drop(target.frame)
        else
            target:UpdatePortraits(event == "PLAYER_TARGET_CHANGED" and "target" or "mouseover")
        end
    end)
    ActionBar.events = events
    -- Begins later than the step window, so both do not read in the same frame.
    local driver, clock = CreateFrame("Frame"), READ_SECONDS / 3
    driver:SetScript("OnUpdate", function(_, elapsed)
        clock = clock + elapsed
        if clock >= READ_SECONDS then
            clock = 0
            ActionBar.Read()
        end
        if use.isLit then
            use:Pulse()
        end
    end)
    ActionBar.Read()
end

---@param index number
---@return Button|table
function Bar:GetButton(index)
    local size, edge = self.size, self.edge
    local button = self.buttons[index]
    if button then
        return button
    end
    button = CreateFrame("Button", self.prefix .. index, self.frame, "SecureActionButtonTemplate")
    button:SetSize(size, size)
    button:SetPoint("BOTTOMLEFT", ((index - 1) % PER_ROW) * (size + GAP), math.floor((index - 1) / PER_ROW) * (size + GAP))
    button:RegisterForClicks("AnyUp", "AnyDown")
    if self.key == "useButtons" then
        button.glow = Theme.Texture(button, "BACKGROUND", Theme.Media("glow"), Theme.colors.accent)
        button.glow:SetDrawLayer("BACKGROUND", -1)
        button.glow:SetPoint("CENTER")
        button.glow:SetSize(size * 2, size * 2)
        button.glow:SetBlendMode("ADD")
        button.glow:Hide()
    end
    button.edge = Theme.Texture(button, "BACKGROUND", nil, self.key == "useButtons" and COLORS.use or COLORS.enemy)
    button.edge:SetAllPoints()
    button.ground = Theme.Texture(button, "BORDER", nil, Theme.colors.panel)
    button.ground:SetPoint("TOPLEFT", edge, -edge)
    button.ground:SetPoint("BOTTOMRIGHT", -edge, edge)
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
    Floating.Forward(button, self.frame)
    self.buttons[index] = button
    return button
end

--- Sign or picture of a button.
---@param button Button|table
---@param action GFActionButton
---@param edge number
local function paint(button, action, edge)
    if action.kind ~= "use" then
        button.edge:SetVertexColor(unpack(COLORS[action.kind]))
    end
    local icon = button.icon
    icon:ClearAllPoints()
    if action.icon then
        icon:SetPoint("TOPLEFT", edge, -edge)
        icon:SetPoint("BOTTOMRIGHT", -edge, edge)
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

---@param actions GFActionButton[]
function Bar:Show(actions)
    local signature = signatureOf(actions)
    if signature ~= self.signature then
        self.signature = signature
        self:Draw(actions)
    end
    Floating.Scale(self.frame)
end

--- Reads the guide addon's buttons. In combat the client allows no change, for nobody.
function ActionBar.Read()
    local use, target = ActionBar.use, ActionBar.target
    if not InCombatLockdown() then
        ---@type GFActionButton[], GFActionButton[]
        local items, people = {}, {}
        local showsItems, showsPeople = Settings.Get("useButtons"), Settings.Get("buttons")
        if showsItems or showsPeople then
            local lead = Sources.GetActive()
            for _, source in ipairs(Sources.Available()) do
                -- Another addon may have a guide open that the character does not follow.
                for _, action in ipairs((not lead or lead.sourceId == source.id) and source.GetButtons() or {}) do
                    if action.kind == "use" and showsItems then
                        items[#items + 1] = action
                    elseif action.kind ~= "use" and showsPeople then
                        people[#people + 1] = action
                    end
                end
            end
        end
        use:Show(items)
        target:Show(people)
        ActionBar.Dock()
    end
    use:UpdateCooldowns()
    target:UpdateCooldowns()
    use:Light(use.frame:IsShown() and ActionBar.IsNear())
end

--- Whether the character is where the current step happens.
---@return boolean
function ActionBar.IsNear()
    local goal, player = ns.Trip.OwnGoal(), ns.Trip.PlayerPoint()
    return goal ~= nil and player ~= nil and not ns.Trip.corpse
        and (ns.Journey.Distance(player, goal) or math.huge) < NEAR_YARDS
end

--- Lights the buttons up, or lets them go dark again.
---@param isLit boolean
function Bar:Light(isLit)
    if self.isLit ~= isLit then
        self.isLit = isLit
        self:Pulse()
    end
end

function Bar:Pulse()
    local share = Settings.Get("motion") and (1 + math.sin(GetTime() * 2 * math.pi / PULSE_SECONDS)) / 2 or 1
    for _, button in ipairs(self.buttons) do
        button.glow:SetShown(self.isLit or false)
        button.glow:SetAlpha(0.35 + 0.65 * share)
    end
end

---@param actions GFActionButton[]
function Bar:Draw(actions)
    local frame, size = self.frame, self.size
    for i, action in ipairs(actions) do
        local button = self:GetButton(i)
        -- A portrait stays as long as the button means the same one.
        local old = button.action
        if not (old and old.kind == action.kind and old.id == action.id and old.icon == action.icon) then
            paint(button, action, self.edge)
            button.cooldown:Clear()
            button.start = nil
        end
        button.action = action
        for _, name in ipairs(ATTRIBUTES) do
            button:SetAttribute(name, action.attributes[name])
        end
        button:Show()
    end
    for i = #actions + 1, #self.buttons do
        self.buttons[i]:Hide()
    end
    local columns, rows = math.min(#actions, PER_ROW), math.ceil(#actions / PER_ROW)
    frame:SetSize(math.max(1, columns * (size + GAP) - GAP), math.max(1, rows * (size + GAP) - GAP))
    frame:SetShown(#actions > 0)
    if self.isLit then
        self:Pulse() -- there may be a new one
    end
end

---@param frame Frame|table
---@param point "TOP"|"BOTTOMLEFT"
---@param x number
---@param y number
local function dock(frame, point, x, y)
    if frame.dockX ~= x or frame.dockY ~= y then
        frame.dockX, frame.dockY = x, y
        frame:ClearAllPoints()
        frame:SetPoint(point, UIParent, "BOTTOMLEFT", x, y)
    end
end

--- Without a place of their own the items sit below the arrow and the targets on top of the step window. Not anchored to
--- them: the client would then lock those in combat as well.
function ActionBar.Dock()
    local items, people = ActionBar.use.frame, ActionBar.target.frame
    local arrow, steps = ns.Arrow.frame, ns.StepWindow.frame
    if not items.isMoving and not Floating.HasPlace(items) and arrow and arrow:GetLeft() then
        local ratio = arrow:GetEffectiveScale() / items:GetEffectiveScale()
        dock(items, "TOP", (arrow:GetLeft() + arrow:GetRight()) / 2 * ratio, (arrow:GetBottom() - ARROW_TEXTS) * ratio)
    end
    if not people.isMoving and not Floating.HasPlace(people) and steps and steps:IsShown() and steps:GetLeft() then
        local ratio = steps:GetEffectiveScale() / people:GetEffectiveScale()
        dock(people, "BOTTOMLEFT", steps:GetLeft() * ratio,
            (steps:GetTop() + math.max(ns.GuideTabs.Above(), steps.side:Above())) * ratio + DOCK_GAP)
    end
end

function Bar:UpdateCooldowns()
    for _, button in ipairs(self.buttons) do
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
function Bar:UpdatePortraits(unit)
    local name = ns.Plain(UnitName(unit))
    if not name then
        return
    end
    for _, button in ipairs(self.buttons) do
        local action = button:IsShown() and button.action
        if action and action.name == name then
            button.icon:ClearAllPoints()
            button.icon:SetPoint("TOPLEFT", 2, -2)
            button.icon:SetPoint("BOTTOMRIGHT", -2, 2)
            button.icon:SetTexCoord(0, 1, 0, 1)
            button.icon:SetVertexColor(1, 1, 1, 1)
            SetPortraitTexture(button.icon, unit)
        end
    end
end
