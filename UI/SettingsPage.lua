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
local ROW_HEIGHT, HEADING_HEIGHT, CARD_GAP = 48, 24, 16
local DENSE_ROW_HEIGHT = 40 -- in the setup, which has less room
local PAGE_TAB_HEIGHT, PAGE_TAB_PADDING, PAGE_TAB_GAP = 30, 12, 14
local DISABLED_ALPHA = 0.4
local SLIDER_WIDTH, VALUE_WIDTH = 190, 46
local SWITCH_WIDTH, SWITCH_HEIGHT, SWATCH = 38, 38, 20
local TAB_HEIGHT, TAB_PADDING = 28, 10
local ACTION_WIDTH, CONTROL_GAP = 130, 16
local PREVIEW_HEIGHT, FRAME_SECONDS = 118, 1 / 30
Page.PREVIEW_HEIGHT = PREVIEW_HEIGHT
local PARCHMENT = { 0.62, 0.52, 0.36, 1 } -- until the map is there
-- The preview shows real ways, as the router finds them through Elwynn Forest for either setting: from the
-- Westbrook Garrison past Goldshire to a task in the east, then on to the Eastvale Logging Camp.
local PREVIEW_ZONE, CENTER_X, CENTER_Y, CORNER_REACH = 1429, 0.535, 0.726, 14
---@type table<string, number[][]>  setting of the ways -> x and y in the zone, one after the other
local PREVIEW_WAYS = {
    roads = {
        {
            0.2417, 0.7397, 0.2463, 0.7535, 0.2646, 0.7776, 0.2944, 0.7776, 0.3220, 0.7844, 0.3380, 0.7776, 0.3564, 0.7604,
            0.3678, 0.7432, 0.3701, 0.6916, 0.3816, 0.6744, 0.3954, 0.6675, 0.4160, 0.6675, 0.4619, 0.6950, 0.4779, 0.6950,
            0.4940, 0.7088, 0.5238, 0.7225, 0.5582, 0.7260, 0.5880, 0.7122, 0.6109, 0.7019,
        },
        {
            0.6109, 0.7019, 0.6339, 0.7363, 0.6637, 0.7397, 0.6729, 0.7363, 0.6912, 0.7122, 0.7119, 0.7122, 0.7325, 0.7260,
            0.7852, 0.7260, 0.8288, 0.6709,
        },
    },
    fast = {
        {
            0.2417, 0.7397, 0.2555, 0.7466, 0.2967, 0.7019, 0.3334, 0.6950, 0.3564, 0.7019, 0.4940, 0.7019,
            0.6109, 0.7019,
        },
        { 0.6109, 0.7019, 0.6568, 0.6709, 0.7623, 0.6709, 0.8013, 0.6675, 0.8288, 0.6709 },
    },
}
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
    ---@type table<string, (Frame|table)[]>
    local floating = {
        arrow = { ns.Arrow.frame }, tracker = { ns.StepWindow.frame }, party = { ns.GroupWindow.frame },
        buttons = ns.ActionBar.use and { ns.ActionBar.use.frame, ns.ActionBar.target.frame },
    }
    Settings.Reset(self.current)
    for _, frame in ipairs(floating[self.current.key] or {}) do
        ns.Floating.Reset(frame)
    end
end

---@param parent Frame|table
---@param item GFSetting
---@return fun()  shows the stored value
---@return number width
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
    end, SWITCH_WIDTH
end

---@param parent Frame|table
---@param item GFSetting
---@return fun()
---@return number width
local function addChoice(parent, item)
    ---@type GFTab[]
    local segments = {}
    for i, choice in ipairs(item.choices) do
        segments[i] = { key = choice, text = L["CHOICE_" .. choice] }
    end
    local control = Theme.Tabs(parent, TAB_HEIGHT, TAB_PADDING, segments, function(choice) Settings.Set(item.key, choice) end)
    control.frame:SetPoint("RIGHT", -PADDING, 0)
    return function() control.Select(Settings.Get(item.key)) end, control.frame:GetWidth()
end

---@param parent Frame|table
---@param item GFSetting
---@return fun()
---@return number width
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
    end, #item.choices * (SWATCH + 12)
end

---@param parent Frame|table
---@param item GFSetting
---@return fun()
---@return number width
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
    end, SLIDER_WIDTH + 8 + VALUE_WIDTH
end

---@type table<string, fun()>
local ACTIONS = {
    windowSize = function() ns.Placement.SetScale(ns.MainWindow.frame, 1) end,
    setup = function() ns.Setup.Open() end,
}

---@param parent Frame|table
---@param item GFSetting
---@return fun()
---@return number width
local function addAction(parent, item)
    local button = Theme.Button(parent, ACTION_WIDTH, ACTIONS[item.key])
    button.SetLabel(L["DO_" .. item.key])
    button.SetStyle("secondary")
    button:SetPoint("RIGHT", -PADDING, 0)
    return function() end, ACTION_WIDTH
end

---@type table<GFSettingKind, fun(parent: table, item: GFSetting): fun(), number>  number: width of the control
local CONTROLS = {
    switch = addSwitch, choice = addChoice, color = addColors, number = addSlider, action = addAction,
}

--- One of the ways of the preview, in pixels from its centre.
---@param way number[]
---@param picture GFMapCanvas
---@param isCurrent boolean
---@return GFPixelPath
local function samplePath(way, picture, isCurrent)
    ---@type GFPathPoint[]
    local points = {}
    for i = 1, #way, 2 do
        points[#points + 1] = {
            wx = (way[i] - CENTER_X) * picture.width, wy = (CENTER_Y - way[i + 1]) * picture.height, instance = 0,
        }
    end
    ---@type GFPixelPath
    local path = { xs = {}, ys = {}, n = 0, mode = "walk", isCurrent = isCurrent }
    for _, point in ipairs(ns.Shape.Round(points, CORNER_REACH)) do
        path.n = path.n + 1
        path.xs[path.n], path.ys[path.n] = point.wx, point.wy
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
    local picture = ns.MapCanvas.NewPicture(frame, width * MAP_SCALE, width * MAP_SCALE * 2 / 3)
    -- Cuts the map to the shape of the cards below it.
    picture.mask = picture.art:CreateMaskTexture()
    picture.mask:SetTexture(Theme.Media("preview-mask"), "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
    picture.mask:SetAllPoints(frame)
    local ground = Theme.Texture(picture.art, "BACKGROUND", nil, PARCHMENT)
    ground:SetAllPoints(frame)
    ground:AddMaskTexture(picture.mask)
    picture.art:SetPoint("CENTER", (0.5 - CENTER_X) * picture.width, (CENTER_Y - 0.5) * picture.height)
    local surface = CreateFrame("Frame", nil, frame)
    surface:SetAllPoints()
    surface:SetFrameLevel(frame:GetFrameLevel() + 5)
    Theme.CardEdge(surface)
    local painter = Painter.New(surface)
    ---@type table<string, GFPixelPath[]>
    local pathsOf = {}
    for style, ways in pairs(PREVIEW_WAYS) do
        pathsOf[style] = { samplePath(ways[1], picture, true), samplePath(ways[2], picture, false) }
    end
    local paths = pathsOf.roads
    local player = Theme.Texture(surface, "OVERLAY", Theme.Media("traveller"), Theme.colors.bright)
    player:SetSize(20, 20)
    player:SetPoint("CENTER", surface, "CENTER", paths[1].xs[1], paths[1].ys[1]) -- all begin and end alike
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
        picture:DrawArt(PREVIEW_ZONE)
        paths = pathsOf[Settings.Get("wayStyle")] or pathsOf.roads
        local xs, ys = paths[1].xs, paths[1].ys
        player:SetRotation(math.atan2(ys[2] - ys[1], xs[2] - xs[1]) - math.pi / 2) -- the picture points up
        look = Painter.Look()
        painter:DrawLines(paths, #paths, look, face)
        painter:DrawMarks(paths, #paths, look, face, GetTime())
    end
end

Page.AddPreview = addPreview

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
---@param rowHeight number
---@return number height
local function addRow(card, item, width, top, refreshers, rowHeight)
    local row = CreateFrame("Frame", nil, card)
    row:SetPoint("TOPLEFT", 0, -top)
    if top > 0 then
        local rule = Theme.Texture(card, "ARTWORK", nil, Theme.colors.border)
        rule:SetSize(width - PADDING * 2, 1)
        rule:SetPoint("TOPLEFT", PADDING, -top)
    end
    local label = Theme.Text(row, "body", Theme.colors.text)
    label:SetPoint("LEFT", row, "TOPLEFT", PADDING, 8 - rowHeight / 2)
    label:SetText(L["SET_" .. item.key])
    local hint = Theme.Text(row, "small", Theme.colors.muted)
    hint:SetText(L["SET_" .. item.key .. "_HINT"])
    local line = hint:GetStringHeight()
    hint:SetPoint("TOPLEFT", PADDING, line / 2 - 9 - rowHeight / 2)
    local refresh, taken = CONTROLS[item.kind](row, item)
    refreshers[#refreshers + 1] = refresh
    -- What does not fit beside the control goes on in the next line, and the row grows with it.
    hint:SetWordWrap(true)
    hint:SetJustifyH("LEFT")
    hint:SetWidth(width - PADDING * 2 - taken - CONTROL_GAP)
    local height = rowHeight + math.ceil(math.max(0, hint:GetStringHeight() - line))
    row:SetSize(width, height)
    if item.needs then
        refreshers[#refreshers + 1] = addCover(row, item)
    end
    return height
end

--- A card with one line for each setting. The caller puts it in its place.
---@param parent Frame|table
---@param items GFSetting[]
---@param width number
---@param refreshers fun()[]  gets what shows the stored values
---@param rowHeight number|nil  dense without
---@return Frame|table
function Page.NewCard(parent, items, width, refreshers, rowHeight)
    local card = CreateFrame("Frame", nil, parent)
    Theme.Card(card, Theme.colors.quiet)
    local height = 0
    for _, item in ipairs(items) do
        height = height + addRow(card, item, width, height, refreshers, rowHeight or DENSE_ROW_HEIGHT)
    end
    card:SetSize(width, height)
    return card
end

---@param body Frame|table
---@param key string
---@param top number
---@return number bottom
local function addHeading(body, key, top)
    local heading = Theme.Text(body, "small", Theme.colors.muted)
    heading:SetPoint("LEFT", body, "TOPLEFT", 0, -top - HEADING_HEIGHT / 2 + 2)
    heading:SetText(L["GROUP_" .. key])
    return top + HEADING_HEIGHT
end

--- The cards of a page or of one of its tabs, below each other.
---@param body Frame|table
---@param groups GFSettingGroup[]
---@param top number
---@param refreshers fun()[]
---@return number bottom
function Page:AddCards(body, groups, top, refreshers)
    for _, group in ipairs(groups) do
        -- The name of the tab is heading enough for a single card.
        if #groups > 1 or not body.isTab then
            top = addHeading(body, group.key, top)
        end
        local card = Page.NewCard(body, group.items, self.width, refreshers, ROW_HEIGHT)
        card:SetPoint("TOPLEFT", 0, -top)
        top = top + card:GetHeight() + CARD_GAP
    end
    return top - CARD_GAP
end

---@param definition GFSettingPage
---@return table
function Page:Build(definition)
    local body = CreateFrame("Frame", nil, self.frame)
    body:SetAllPoints()
    ---@type fun()[]
    local refreshers = {}
    local top = 0
    if definition.key == "route" then
        top = addHeading(body, "preview", top)
        refreshers[1] = addPreview(body, self.width, top)
        top = top + PREVIEW_HEIGHT + CARD_GAP
    end
    if definition.key == "others" then
        top = addHeading(body, "states", top)
        top = ns.Setup.AddStates(body, self.width, top, refreshers) + CARD_GAP
    end
    body.refreshers = refreshers
    if not definition.tabs then
        body.needed = self:AddCards(body, definition.groups, top, refreshers)
        return body
    end
    ---@type table<string, Frame|table>
    local sheets = {}
    ---@type GFTab[]
    local tabs = {}
    body.needed = 0
    for i, tab in ipairs(definition.tabs) do
        tabs[i] = { key = tab.key, text = L["TAB_" .. tab.key] }
        local sheet = CreateFrame("Frame", nil, body)
        sheet:SetAllPoints()
        sheet.isTab, sheets[tab.key] = true, sheet
        body.needed = math.max(body.needed, self:AddCards(sheet, tab.groups, top + PAGE_TAB_HEIGHT + PAGE_TAB_GAP, refreshers))
    end
    ---@param key string
    local function open(key)
        body.tabs.Select(key)
        for sheetKey, sheet in pairs(sheets) do
            sheet:SetShown(sheetKey == key)
        end
    end
    body.tabs = Theme.Tabs(body, PAGE_TAB_HEIGHT, PAGE_TAB_PADDING, tabs, open)
    body.tabs.frame:SetPoint("TOPLEFT", -PAGE_TAB_PADDING, -top)
    body.sheets = sheets
    open(tabs[1].key)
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
