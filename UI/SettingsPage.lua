local _, ns = ...

local L, Theme, Settings, Painter = ns.L, ns.Theme, ns.Settings, ns.RoutePainter

-- The settings beside the list of their pages. Every control is built from its definition
-- in Core/Settings.lua, so nothing here knows single settings.
---@class GFSettingsPage
---@field frame Frame|table
---@field pages table<string, table>  built when first shown
---@field current GFSettingPage
local Page = {}
Page.__index = Page
ns.SettingsPage = Page

-- The way back to the original state stands above the page, in line with its title.
local PADDING, TITLE_OFFSET = 16, 44
-- Settings of a group share a card.
local ROW_HEIGHT, HEADING_HEIGHT, CARD_GAP = 40, 24, 6
local DISABLED_ALPHA = 0.4
local SLIDER_WIDTH, VALUE_WIDTH = 190, 46
local SWITCH_WIDTH, SWITCH_HEIGHT, SWATCH = 38, 38, 20
local TAB_HEIGHT, TAB_PADDING = 28, 10
local PREVIEW_HEIGHT, FRAME_SECONDS = 118, 1 / 30
-- Colour until the map is there, and the zone for places without one (Durotar).
local PARCHMENT, SOME_ZONE = { 0.62, 0.52, 0.36, 1 }, 1411
local MAP_SCALE = 1.5 -- of the map behind the preview, so its strokes are as fine as in the game

---@param parent Frame|table
---@param width number
---@param height number
---@return GFSettingsPage
function Page.New(parent, width, height)
    local self = setmetatable({ pages = {}, current = Settings.PAGES[1], width = width, height = height }, Page)
    local frame = CreateFrame("Frame", nil, parent)
    frame:SetSize(width, height)
    frame:SetFrameLevel(parent:GetFrameLevel() + 32)
    ns.Placement.Forward(frame)
    self.frame = frame
    self.reset = Theme.Button(frame, 130, function() self:ResetPage() end)
    self.reset.SetLabel(L.RESET_PAGE)
    self.reset.SetStyle("secondary", L.RESET_PAGE_HINT)
    self.reset:SetPoint("RIGHT", frame, "TOPRIGHT", -40, TITLE_OFFSET)
    frame:Hide()
    Settings.OnChange(function()
        if frame:IsShown() then
            self:Refresh()
        end
    end)
    return self
end

--- Also brings back a floating window that was dragged somewhere else.
function Page:ResetPage()
    local floating = { arrow = ns.Arrow.frame, tracker = ns.StepWindow.frame, buttons = ns.ActionBar.frame, party = ns.GroupWindow.frame }
    Settings.Reset(self.current)
    if floating[self.current.key] then
        ns.Floating.Reset(floating[self.current.key])
    end
end

---@param parent Frame|table
---@param item GFSetting
---@return fun()  shows the stored value
local function addSwitch(parent, item)
    local button = CreateFrame("Button", nil, parent)
    button:SetSize(SWITCH_WIDTH, SWITCH_HEIGHT)
    button:SetPoint("RIGHT", -PADDING, 0)
    local ground = Theme.Texture(button, "ARTWORK", Theme.Media("pill"), Theme.colors.track)
    ground:SetAllPoints()
    local knob = Theme.Texture(button, "OVERLAY", Theme.Media("disc"), Theme.colors.bright)
    knob:SetSize(13, 13)
    button:SetScript("OnClick", function()
        Settings.Set(item.key, not Settings.Get(item.key))
        Settings.PlaySound("switch")
    end)
    ---@type number|nil  0 off, 1 on, between them while it moves
    local at
    return function()
        local isOn = Settings.Get(item.key)
        ground:SetVertexColor(unpack(isOn and Theme.colors.accent or Theme.colors.track))
        local from, to = at or isOn and 1 or 0, isOn and 1 or 0
        ns.Motion.Run(knob, ns.Motion.GLIDE, function(share)
            at = from + (to - from) * share
            knob:SetPoint("CENTER", button, "CENTER", at * 18 - 9, 0)
        end)
    end
end

---@param parent Frame|table
---@param item GFSetting
---@return fun()
local function addChoice(parent, item)
    ---@type GFTab[]
    local segments = {}
    for i, choice in ipairs(item.choices) do
        segments[i] = { key = choice, text = L["CHOICE_" .. choice] }
    end
    local control = Theme.Tabs(parent, TAB_HEIGHT, TAB_PADDING, segments, function(choice) Settings.Set(item.key, choice) end)
    control.frame:SetPoint("RIGHT", -PADDING, 0)
    return function() control.Select(Settings.Get(item.key)) end
end

---@param parent Frame|table
---@param item GFSetting
---@return fun()
local function addColors(parent, item)
    ---@type table<string, Texture|table>
    local rings = {}
    for i, choice in ipairs(item.choices) do
        local button = CreateFrame("Button", nil, parent)
        button:SetSize(SWATCH + 8, SWATCH + 8)
        button:SetPoint("RIGHT", -PADDING - (#item.choices - i) * (SWATCH + 12), 0)
        local disc = Theme.Texture(button, "ARTWORK", Theme.Media("disc"), Theme.lineColors[choice])
        disc:SetSize(SWATCH - 4, SWATCH - 4)
        disc:SetPoint("CENTER")
        rings[choice] = Theme.Texture(button, "OVERLAY", Theme.Media("ring"), Theme.colors.bright)
        rings[choice]:SetAllPoints()
        button:SetScript("OnClick", function()
            Settings.Set(item.key, choice)
            Settings.PlaySound("switch")
        end)
        button:SetScript("OnEnter", function()
            ns.Tip:SetOwner(button, "ANCHOR_TOP")
            ns.Tip:SetText(L["CHOICE_" .. choice])
            ns.Tip:Show()
        end)
        button:SetScript("OnLeave", function() ns.Tip:Hide() end)
    end
    return function()
        for choice, ring in pairs(rings) do
            ring:SetShown(choice == Settings.Get(item.key))
        end
    end
end

---@param parent Frame|table
---@param item GFSetting
---@return fun()
local function addSlider(parent, item)
    local value = Theme.Text(parent, "body", Theme.colors.bright)
    value:SetWidth(VALUE_WIDTH)
    value:SetJustifyH("RIGHT")
    value:SetPoint("RIGHT", -PADDING, 0)
    local slider = Theme.Slider(parent, SLIDER_WIDTH, function(share)
        Settings.Set(item.key, item.min + share * (item.max - item.min))
    end)
    slider:SetPoint("RIGHT", value, "LEFT", -8, 0)
    return function()
        local stored = Settings.Get(item.key)
        value:SetText(("%g"):format(stored) .. (item.unit and " " .. item.unit or ""))
        slider:SetValue((stored - item.min) / (item.max - item.min))
    end
end

---@type table<string, fun()>
local ACTIONS = {
    windowSize = function() ns.Placement.SetScale(ns.MainWindow.frame, 1) end,
}

---@param parent Frame|table
---@param item GFSetting
---@return fun()
local function addAction(parent, item)
    local button = Theme.Button(parent, 130, ACTIONS[item.key])
    button.SetLabel(L["DO_" .. item.key])
    button.SetStyle("secondary")
    button:SetPoint("RIGHT", -PADDING, 0)
    return function() end
end

---@type table<GFSettingKind, fun(parent: table, item: GFSetting): fun()>
local CONTROLS = {
    switch = addSwitch, choice = addChoice, color = addColors, number = addSlider, action = addAction,
}

--- A path that winds from left to right through the preview.
---@param from number
---@param to number
---@param mode GFTravelMode
---@param isCurrent boolean
---@return GFPixelPath
local function samplePath(from, to, mode, isCurrent)
    ---@type GFPixelPath
    local path = { xs = {}, ys = {}, n = 0, mode = mode, isCurrent = isCurrent }
    for x = from, to, 6 do
        path.n = path.n + 1
        path.xs[path.n], path.ys[path.n] = x, 24 * math.sin(x / 62) + 8 * math.sin(x / 23)
    end
    return path
end

--- The route as it will look, moving like in the game.
---@param parent Frame|table
---@param width number
---@param top number
---@return fun()
local function addPreview(parent, width, top)
    local frame = CreateFrame("Frame", nil, parent)
    frame:SetSize(width, PREVIEW_HEIGHT)
    frame:SetPoint("TOPLEFT", 0, -top)
    frame:SetClipsChildren(true)
    Theme.Texture(frame, "BACKGROUND", nil, PARCHMENT):SetAllPoints()
    local picture = ns.MapCanvas.NewPicture(frame, width * MAP_SCALE, width * MAP_SCALE * 2 / 3)
    picture.art:SetPoint("CENTER")
    local surface = CreateFrame("Frame", nil, frame)
    surface:SetAllPoints()
    surface:SetFrameLevel(frame:GetFrameLevel() + 5)
    local painter = Painter.New(surface)
    local edge = width / 2 - 30
    local first, second = -edge + (2 * edge) * 0.58, -edge + (2 * edge) * 0.84
    first, second = -edge + math.floor((first + edge) / 6) * 6, -edge + math.floor((second + edge) / 6) * 6
    local paths = {
        samplePath(-edge, first, "walk", true), samplePath(first, second, "walk", false),
        samplePath(second, edge, "fly", false),
    }
    local player = Theme.Texture(surface, "OVERLAY", Theme.Media("traveller"), Theme.colors.bright)
    player:SetSize(20, 20)
    player:SetPoint("CENTER", surface, "CENTER", paths[1].xs[1], paths[1].ys[1])
    player:SetRotation(-math.pi / 3)
    ---@type GFFace
    local face = { radius = width / 2, halfHeight = PREVIEW_HEIGHT / 2 }
    ---@type GFNodeKind[]
    local kinds = { "complete", "turnin" }
    for i, kind in ipairs(kinds) do
        local sign, path = Theme.Medal(surface), paths[i]
        local icon, color = Theme.Sign({ kind = kind })
        sign:SetSign(i == 1 and 26 or 20, icon, color, i == 1 and Theme.colors.bright or nil)
        sign:SetPoint("CENTER", surface, "CENTER", path.xs[path.n], path.ys[path.n])
    end
    local look = Painter.Look()
    local clock = 0
    frame:SetScript("OnUpdate", function(_, elapsed)
        clock = clock + elapsed
        if clock >= FRAME_SECONDS and Painter.IsMoving(look) then
            clock = 0
            painter:DrawMarks(paths, #paths, look, face, GetTime())
        end
    end)
    return function()
        local map = C_Map.GetBestMapForUnit("player")
        local layers = map and C_Map.GetMapArtLayers(map)
        picture:DrawArt(layers and layers[1] and map or SOME_ZONE)
        look = Painter.Look()
        painter:DrawLines(paths, #paths, look, face)
        painter:DrawMarks(paths, #paths, look, face, GetTime())
    end
end

--- Greys out what does nothing right now and says why.
---@param row Frame|table
---@param item GFSetting
---@return fun()
local function addCover(row, item)
    local cover = CreateFrame("Frame", nil, row:GetParent())
    cover:SetAllPoints(row)
    cover:SetFrameLevel(row:GetFrameLevel() + 20)
    cover:EnableMouse(true)
    cover:SetScript("OnEnter", function()
        local obstacle = Settings.Obstacle(item)
        if obstacle then
            ns.Tip:SetOwner(cover, "ANCHOR_CURSOR")
            ns.Tip:SetText(L["SET_" .. item.key])
            local r, g, b = unpack(Theme.colors.text)
            ns.Tip:AddLine(L.SETTING_NEEDS:format(L["SET_" .. obstacle]), r, g, b, true)
            ns.Tip:Show()
        end
    end)
    cover:SetScript("OnLeave", function() ns.Tip:Hide() end)
    return function()
        local isBlocked = Settings.Obstacle(item) ~= nil
        cover:SetShown(isBlocked)
        row:SetAlpha(isBlocked and DISABLED_ALPHA or 1)
    end
end

--- One line of a card: what it is on the left, its control on the right.
---@param card Frame|table
---@param item GFSetting
---@param width number
---@param top number
---@param refreshers fun()[]
---@return number height
local function addRow(card, item, width, top, refreshers)
    local row = CreateFrame("Frame", nil, card)
    row:SetSize(width, ROW_HEIGHT)
    row:SetPoint("TOPLEFT", 0, -top)
    if top > 0 then
        local rule = Theme.Texture(card, "ARTWORK", nil, Theme.colors.border)
        rule:SetSize(width - PADDING * 2, 1)
        rule:SetPoint("TOPLEFT", PADDING, -top)
    end
    local label = Theme.Text(row, "body", Theme.colors.text)
    label:SetPoint("LEFT", PADDING, 8)
    label:SetText(L["SET_" .. item.key])
    local hint = Theme.Text(row, "small", Theme.colors.muted)
    hint:SetPoint("LEFT", PADDING, -9)
    hint:SetText(L["SET_" .. item.key .. "_HINT"])
    refreshers[#refreshers + 1] = CONTROLS[item.kind](row, item)
    if item.needs then
        refreshers[#refreshers + 1] = addCover(row, item)
    end
    return ROW_HEIGHT
end

---@param definition GFSettingPage
---@return table
function Page:Build(definition)
    local body = CreateFrame("Frame", nil, self.frame)
    body:SetAllPoints()
    ---@type fun()[]
    local refreshers = {}
    local top = 0
    ---@param key string
    local function addHeading(key)
        local heading = Theme.Text(body, "small", Theme.colors.muted)
        heading:SetPoint("LEFT", body, "TOPLEFT", 0, -top - HEADING_HEIGHT / 2 + 4)
        heading:SetText(L["GROUP_" .. key])
        top = top + HEADING_HEIGHT - 4
    end
    if definition.key == "route" then
        addHeading("preview")
        refreshers[1] = addPreview(body, self.width, top)
        top = top + PREVIEW_HEIGHT + CARD_GAP
    end
    ---@param key string
    ---@param items GFSetting[]
    local function addCard(key, items)
        addHeading(key)
        local card = CreateFrame("Frame", nil, body, "BackdropTemplate")
        Theme.Panel(card, Theme.colors.quiet)
        card:SetPoint("TOPLEFT", 0, -top)
        local height = 0
        for _, item in ipairs(items) do
            height = height + addRow(card, item, self.width, height, refreshers)
        end
        card:SetSize(self.width, height)
        top = top + height + CARD_GAP
    end
    for _, group in ipairs(definition.groups) do
        local items = Settings.Shown(group)
        if #items > 0 then
            addCard(group.key, items)
        end
    end
    body.refreshers, body.needed = refreshers, top - CARD_GAP
    return body
end

---@param definition GFSettingPage
function Page:Show(definition)
    self.current = definition
    self.pages[definition.key] = self.pages[definition.key] or self:Build(definition)
    for key, body in pairs(self.pages) do
        body:SetShown(key == definition.key)
    end
    self.frame:Show()
    self:Refresh()
end

function Page:Refresh()
    for _, refresh in ipairs(self.pages[self.current.key].refreshers) do
        refresh()
    end
end

function Page:Hide()
    self.frame:Hide()
end
