local _, ns = ...

local L, Theme, Journey, Sources, Geo = ns.L, ns.Theme, ns.Journey, ns.Sources, ns.Geo
local DungeonIndex, Walks = ns.DungeonIndex, ns.Walks
local Routes, Settings, Placement, Motion = ns.Routes, ns.Settings, ns.Placement, ns.Motion

-- The window. A rail at the left leads to its areas: the library (categories, guides, what
-- the picked one is about), the route (steps beside a large map) and the settings. In the
-- small form only the map is left. The lists are filled by UI/WindowLists.lua, adapting
-- routes happens in UI/WindowRoute.lua.
---@class GFMainWindow
---@field scan GFScanState|nil       guides are being searched for dungeons
---@field isDetached boolean         the player looks at another place than the current step
local Window = {
    time = 0,
    speed = 1,
    isPlaying = false,
    isDetached = false,
    isInCombat = false,
    wholeJourney = false,
    ---@type "zone"|"continent"|"world"|"tree"
    view = "zone",
    ---@type "guides"|"stations"|"dungeons"|"items"|"route"|"settings"|"news"
    mode = "guides",
    ---@type GFDungeonWish
    wish = "any",
    ---@type table<string, boolean>
    expanded = {},
    ---@type "recommended"|"ideal"|"favorites"|"all"|"own"|"yes"|"no"
    category = "recommended",
    query = "",
    ---@type number|nil, number|nil  only guides between these levels
    levelFrom = nil, levelTo = nil,
    -- What a guide made for the character should be like.
    ---@type { target: number, dungeons: boolean, guides: boolean, picks: table<string, boolean>|nil, isParty: boolean, groupQuests: boolean, skipCollect: boolean }
    ideal = { target = ns.Composer.MAX_LEVEL, dungeons = false, guides = true, picks = nil, isParty = false, isShared = false, groupQuests = false, skipCollect = false },
    ---@type table<string, boolean>  groups closed while the filter is on
    folded = {},
    ---@type table<string, boolean>  closed addons in the lists of guides
    closedSources = {},
    ---@type string|nil  name of the dungeon whose guides are listed
    dungeon = nil,
    ---@type GFItemVerdict, number|nil, GFItemReport[]|nil  quest items in the bags
    itemCategory = "useless", itemId = nil, itemReports = nil,
}
ns.MainWindow = Window

---@alias GFArea "library"|"route"|"settings"|"news"|"map"

local RAIL_WIDTH, SIDE_WIDTH, BROWSE_WIDTH, DETAIL_WIDTH = 84, 212, 534, 370
local LIST_WIDTH, MAP_WIDTH = 316, 800
local MAP_HEIGHT = math.floor(MAP_WIDTH * 668 / 1002)
local HEADER_HEIGHT, CARD_HEIGHT, CONTROLS_HEIGHT = 56, 66, 42
local WINDOW_WIDTH = RAIL_WIDTH + LIST_WIDTH + MAP_WIDTH
local WINDOW_HEIGHT = HEADER_HEIGHT + MAP_HEIGHT + CARD_HEIGHT + CONTROLS_HEIGHT
-- Heads of the columns: with a large title, and beside the map.
local PAGE_TOP, LIST_TOP, FOOTER_HEIGHT, TAB_HEIGHT = 92, 132, 56, 34
local BUTTON_ROW = 36 -- from one row of buttons to the next
-- Lines above the steps, below the logo: way back while adapting, name, series.
local EDIT_LINE, NAME_LINE, SERIES_LINE = -75, -94, -115
local PADDING, GAP, WIDE = 16, 8, 24
local FILTER_WIDTH = 250
local RAIL_ROW, RAIL_ICON, EMBLEM_SIZE = 62, 22, 46
local RAIL_GAP, RAIL_RULE = 28, 36 -- between the guides and the tools beside them
local GLYPH, TAB_PADDING = 28, 11
-- Dark ground behind the buttons in the corner, where a map lies below them.
local CORNER_HEIGHT, CORNER_EDGE, CORNER_GAP, CORNER_COLOR = 34, 8, 2, { 0.02, 0.02, 0.06, 0.7 }
local CARD_LEFT, CARD_ARROWS = 66, 64
local WALK_REFRESH_SECONDS = 1
local RULE_LEVELS = 28 -- of the lines between the columns, above everything on a map
local LEGEND_LEVELS = 40 -- above map and tree
local BUTTON_WIDTH = 100 -- until a button gets its text
local SLIDER_WIDTH = MAP_WIDTH - (GLYPH + PADDING + GAP) * 2
---@type ("world"|"continent"|"zone")[]  from far to near
local ZOOM = { "world", "continent", "zone" }
local SPEEDS = { 1, 2, 5, 10 }
---@type table<string, GFArea>
local AREAS = {
    guides = "library", dungeons = "library", items = "library", stations = "route", route = "route", settings = "settings",
    news = "news",
}
-- What lights up in the rail.
---@type table<string, string>
local RAIL_KEYS = { route = "stations" }
---@type GFTravelMode[]
local LEGEND = { "walk", "fly", "hearth", "ship", "death" }
---@type GFNodeKind[]
local LEGEND_SIGNS = { "accept", "complete", "turnin", "dungeon" }

---@generic T
---@param values T[]
---@param current T
---@return T
local function nextValue(values, current)
    for i, value in ipairs(values) do
        if value == current then
            return values[i % #values + 1]
        end
    end
    return values[1]
end

function Window:Create()
    local frame = CreateFrame("Frame", "GuideFusionWindow", UIParent, "BackdropTemplate")
    self.frame = frame
    frame:SetSize(GuideFusionDB.isCompact and MAP_WIDTH or WINDOW_WIDTH, WINDOW_HEIGHT)
    frame:SetFrameStrata("HIGH")
    Theme.Panel(frame, Theme.colors.background)
    Theme.Shadow(frame)
    Theme.Border(frame)
    tinsert(UISpecialFrames, "GuideFusionWindow")
    Placement.Attach(frame, WINDOW_WIDTH, WINDOW_HEIGHT)

    self:CreateGrounds()
    self:CreateRail()
    self:CreateSide()
    self:CreateLists()
    self:CreateMap()
    self:CreateHeads()
    self:CreateFooter()
    self:CreateCard()
    self:CreateLegend()
    self:CreateControls()
    self.settings = ns.SettingsPage.New(frame, WINDOW_WIDTH - RAIL_WIDTH - SIDE_WIDTH - WIDE * 2, WINDOW_HEIGHT - PAGE_TOP - PADDING)
    self.settings.frame:SetPoint("TOPLEFT", RAIL_WIDTH + SIDE_WIDTH + WIDE, -PAGE_TOP)
    self:PlaceNews(self.settings.width, WINDOW_HEIGHT - PAGE_TOP - PADDING, RAIL_WIDTH + SIDE_WIDTH + WIDE, PAGE_TOP)
    self:Arrange()
    self:ApplySettings()
    Settings.OnChange(function() self:ApplySettings() end)
    self.isInCombat = InCombatLockdown()
    frame:RegisterEvent("PLAYER_REGEN_DISABLED")
    frame:RegisterEvent("PLAYER_REGEN_ENABLED")
    frame:SetScript("OnEvent", function(_, event)
        self.isInCombat = event == "PLAYER_REGEN_DISABLED"
        self:RefreshControls()
        self:StepAside()
    end)
    frame:SetScript("OnUpdate", function(_, elapsed) self:OnUpdate(elapsed) end)
    frame:SetScript("OnShow", function()
        Motion.Fade(frame, 0, Settings.Get("windowAlpha") / 100)
        self:OnShow()
    end)
    frame:SetScript("OnHide", function()
        self.isClosing = false
        Motion.Stop(frame)
        self:SetPlaying(false)
        DungeonIndex.Stop()
        Walks.Stop()
        Routes.CancelCreate()
        ns.Ideal.Cancel()
        self.isCreating = false
        self.scan = nil
        self.loader:Hide()
    end)
    frame:Hide()
end

function Window:ApplySettings()
    local style = Settings.Get("wayStyle")
    if self.wayStyle and self.wayStyle ~= style and self.journey then
        Walks.Forget(self.journey)
        self:FindWalks()
    end
    self.wayStyle = style
    if not Motion.IsRunning(self.frame) then
        self.frame:SetAlpha(Settings.Get("windowAlpha") / 100)
    end
end

--- Makes room for the fight and comes back afterwards, if the player wants that.
function Window:StepAside()
    if self.isInCombat and Settings.Get("windowCombat") and self.frame:IsShown()
        and not self.panel.route and not self.isCreating then
        self.isAside = true
        self.frame:Hide()
    elseif not self.isInCombat and self.isAside then
        self.isAside = false
        self.frame:Show()
    end
end

--- Facets, tones of the columns and the hairlines between them.
function Window:CreateGrounds()
    local frame = self.frame
    self.railGround = Theme.Texture(frame, "BACKGROUND", nil, Theme.colors.sidebar)
    self.railGround:SetPoint("TOPLEFT", 1, -1)
    self.railGround:SetPoint("BOTTOMLEFT", 1, 1)
    self.railGround:SetWidth(RAIL_WIDTH)
    self.columnGround = Theme.Texture(frame, "BACKGROUND", nil, Theme.colors.column)
    self.columnGround:SetPoint("TOPLEFT", RAIL_WIDTH + 1, -1)
    self.columnGround:SetPoint("BOTTOMLEFT", RAIL_WIDTH + 1, 1)
    local facets = Theme.Facets(frame, PAGE_TOP + 40, 1)
    facets:SetPoint("TOPLEFT", 1, -1)
    facets:SetPoint("TOPRIGHT", -1, -1)

    -- Above the maps, which reach up to the lines beside them.
    local lines = CreateFrame("Frame", nil, frame)
    lines:SetAllPoints()
    lines:SetFrameLevel(frame:GetFrameLevel() + RULE_LEVELS)
    ---@param isUpright boolean
    ---@return Texture|table
    local function rule(isUpright)
        local line = Theme.Rule(lines)
        if isUpright then
            line:SetHeight(WINDOW_HEIGHT - 2)
        end
        return line
    end
    self.railRule, self.columnRule, self.detailRule = rule(true), rule(true), rule(true)
    self.detailRule:SetVertexColor(unpack(Theme.colors.solidBorder))
    self.railRule:SetPoint("TOPLEFT", RAIL_WIDTH, -1)
    self.detailRule:SetPoint("TOPLEFT", RAIL_WIDTH + SIDE_WIDTH + BROWSE_WIDTH, -1)
    self.cardRule = rule(false)
    self.cardRule:SetWidth(MAP_WIDTH)
end

--- Leads to the areas of the window: a sign with its name below.
---@param key string
---@param icon string
---@param text string
---@param onClick fun()
---@return Button|table
function Window:CreateRailButton(key, icon, text, top, onClick)
    local button = CreateFrame("Button", nil, self.modeTabs.frame)
    button:SetSize(RAIL_WIDTH - 1, RAIL_ROW)
    button:SetPoint("TOPLEFT", 1, -top)
    button.top = top
    button.wash = Theme.Texture(button, "BACKGROUND", Theme.Media("fade"), Theme.colors.hover)
    button.wash:SetAllPoints()
    button.wash:Hide()
    button.icon = Theme.Texture(button, "ARTWORK", Theme.Media(icon), Theme.colors.muted)
    button.icon:SetSize(RAIL_ICON, RAIL_ICON)
    button.icon:SetPoint("TOP", 0, -12)
    button.label = Theme.Text(button, "small", Theme.colors.muted)
    button.label:SetPoint("BOTTOM", 0, 9)
    button.label:SetText(text)
    button:SetScript("OnEnter", function() Motion.Light(button.wash, true) end)
    button:SetScript("OnLeave", function() Motion.Light(button.wash, false) end)
    button:SetScript("OnClick", function()
        if self.isCreating then
            return
        elseif self.panel.route then
            self:LeaveEditor(onClick)
            return
        end
        Settings.PlaySound("tab")
        onClick()
    end)
    self.modeTabs.buttons[key] = button
    return button
end

function Window:CreateRail()
    local rail = CreateFrame("Frame", nil, self.frame)
    rail:SetPoint("TOPLEFT")
    rail:SetSize(RAIL_WIDTH, WINDOW_HEIGHT)
    local emblem = Theme.Texture(rail, "ARTWORK", Theme.Media("emblem"), Theme.colors.bright)
    emblem:SetSize(EMBLEM_SIZE, EMBLEM_SIZE)
    emblem:SetPoint("TOP", 0, -20)
    local ground = Theme.Texture(rail, "BACKGROUND", Theme.Media("fade"), Theme.colors.selected)
    ground:SetSize(RAIL_WIDTH - 1, RAIL_ROW)
    local edge = Theme.Texture(rail, "ARTWORK", nil, Theme.colors.accent)
    edge:SetSize(2, RAIL_ROW)
    local marker = Motion.NewMarker(function(top)
        ground:SetPoint("TOPLEFT", 1, -top)
        edge:SetPoint("TOPLEFT", 1, -top)
    end, function(isShown)
        ground:SetShown(isShown)
        edge:SetShown(isShown)
    end)
    ---@type table<string, Button|table>
    local buttons = {}
    self.modeTabs = { frame = rail, buttons = buttons, Select = function(mode)
        mode = RAIL_KEYS[mode] or mode
        for key, button in pairs(buttons) do
            local isSelected = key == mode
            button.isSelected = isSelected
            if isSelected then
                marker:MoveTo(button.top, RAIL_ROW)
            end
            button.icon:SetVertexColor(unpack(isSelected and Theme.colors.accent or Theme.colors.text))
            button.label:SetTextColor(unpack(isSelected and Theme.colors.bright or Theme.colors.muted))
        end
    end }
    local bottom = WINDOW_HEIGHT - 10
    self:CreateRailButton("guides", "book", L.GUIDES, PAGE_TOP, function() self:ShowGuides() end)
    self:CreateRailButton("stations", "chart", L.ROUTE, PAGE_TOP + RAIL_ROW, function() self:ShowMap() end)
    self:CreateRailButton("dungeons", "dungeon", L.DUNGEONS, PAGE_TOP + RAIL_ROW * 2, function() self:ShowDungeons() end)
    -- Looking through the bags has nothing to do with guides, so it stands apart.
    local tools = PAGE_TOP + RAIL_ROW * 3 + RAIL_GAP
    local rule = Theme.Rule(rail)
    rule:SetWidth(RAIL_RULE)
    rule:SetPoint("TOP", 0, -tools + RAIL_GAP / 2)
    self:CreateRailButton("items", "bag", L.ITEMS_TITLE, tools, function() self:ShowItems() end)
    self:CreateRailButton("news", "rows", L.NEWS, bottom - RAIL_ROW * 2, function() self:ShowNews() end)
    self:CreateRailButton("settings", "gear", L.SETTINGS, bottom - RAIL_ROW, function() self:ShowSettings() end)
end

--- Second column of library and settings: name, search, categories, the running guide.
function Window:CreateSide()
    -- The logo has the same place in all areas, so it belongs to none of them.
    local brand = CreateFrame("Frame", nil, self.frame)
    self.brand = brand
    brand:SetPoint("TOPLEFT", RAIL_WIDTH, 0)
    brand:SetSize(SIDE_WIDTH, PAGE_TOP)
    local name = Theme.Texture(brand, "ARTWORK", Theme.Media("logo"), Theme.colors.bright)
    name:SetSize(160, 40)
    name:SetPoint("TOP", 0, -24)
    local side = CreateFrame("Frame", nil, self.frame)
    self.sideFrame = side
    side:SetPoint("TOPLEFT", RAIL_WIDTH, 0)
    side:SetSize(SIDE_WIDTH, WINDOW_HEIGHT)
    self.search = Theme.SearchField(side, SIDE_WIDTH - PADDING * 2, L.SEARCH_GUIDE, function(query)
        self.query = query
        self:ShowGuides()
    end)
    self.search:SetPoint("TOPLEFT", PADDING, -PAGE_TOP + 8)
    self.side = ns.GuideList.New(side, SIDE_WIDTH + 6, WINDOW_HEIGHT - PAGE_TOP - 140)
    self.current = self:CreateCurrent(side, SIDE_WIDTH)
    self.progress = self:CreateProgress(side, SIDE_WIDTH)
    -- Below the pages of the settings. The library has the running guide there.
    self.version = Theme.Text(side, "small", Theme.colors.muted)
    self.version:SetPoint("BOTTOM", 0, PADDING)
    self.version:SetText(L.VERSION:format(ns.VERSION))
end

--- The list beside it, its editor, and what the picked guide is about.
function Window:CreateLists()
    local frame = self.frame
    self.list = ns.GuideList.New(frame, LIST_WIDTH, WINDOW_HEIGHT - LIST_TOP - FOOTER_HEIGHT)
    self.loader = ns.Loader.New(frame, LIST_WIDTH, WINDOW_HEIGHT - LIST_TOP)
    self.loader.frame:ClearAllPoints()
    self.loader.frame:SetPoint("TOPLEFT", self.list.frame)
    self.loader.frame:SetPoint("BOTTOMRIGHT", self.list.frame)
    self.loader.frame:SetFrameLevel(frame:GetFrameLevel() + 30)
    self.loader.frame:EnableMouse(true)
    self.detail = ns.GuideDetail.New(frame, DETAIL_WIDTH, WINDOW_HEIGHT)
    self.detail.frame:SetPoint("TOPRIGHT")

    self.panel = ns.RoutePanel.New(frame, LIST_WIDTH - PADDING * 2 + 6)
    self.panel.tabs.frame:SetPoint("TOPLEFT", RAIL_WIDTH + PADDING - 12, -LIST_TOP + 4)
    self.panel.frame:SetPoint("TOPLEFT", RAIL_WIDTH + PADDING, -LIST_TOP - 36)
    self.panel.onRefresh = function() self:ShowRoute() end
    self.panel.onChange = function(before, text) self:OnRouteChanged(before, text) end
    self.panel.onLeave = function()
        local onLeft = self.afterEditor
        self.afterEditor = nil
        self:LeaveRoute()
        if onLeft then
            onLeft()
        end
    end
    self.panel.onDelete = function(route)
        Routes.Delete(route)
        self:LeaveRoute()
    end
end

function Window:CreateMap()
    local frame = self.frame
    self.canvas = ns.MapCanvas.New(frame, MAP_WIDTH)
    self.canvas.frame:SetPoint("TOPRIGHT", 0, -HEADER_HEIGHT)
    self.canvas.onNodeClick = function(index) self:Visit(index) end
    self.canvas.onNodeMenu = function(nodes)
        if self.panel.route then
            self:ShowRemoveMenu(nodes)
        else
            ns.TargetMenu.ShowFor(nodes[#nodes])
        end
    end
    self.canvas.onPlace = ns.TargetMenu.LeadToPoint
    self.canvas.onZoom = function(step) self:Zoom(step) end

    self.tree = ns.JourneyTree.New(frame, MAP_WIDTH, MAP_HEIGHT)
    self.tree.frame:SetPoint("TOPLEFT", self.canvas.frame)
    self.tree.onNodeClick = self.canvas.onNodeClick
    self.tree.onNodeMenu = self.canvas.onNodeMenu

    self.menu = ns.Menu.New(frame)
end

--- Field with the levels, beside the title of the guides.
---@return GFLevelRange
function Window:CreateLevelFilter()
    return ns.LevelRange.New(self.frame, FILTER_WIDTH, ns.Composer.MAX_LEVEL, function(from, to)
        self.levelFrom, self.levelTo, self.folded = from, to, {}
        if self.levelFilter.frame:IsShown() then
            self:ShowGuides()
            self.list:ScrollTo(0)
        end
    end)
end

--- Titles of all areas and the row above the map.
function Window:CreateHeads()
    local frame = self.frame
    local close = Theme.GlyphButton(frame, GLYPH, "close", function() self:Toggle() end)
    close:SetPoint("TOPRIGHT", -PADDING + 4, -(HEADER_HEIGHT - GLYPH) / 2)
    close:SetFrameLevel(frame:GetFrameLevel() + LEGEND_LEVELS) -- also above the picture of a guide
    self.closeButton = close
    self.compactButton = Theme.GlyphButton(frame, GLYPH, "sidebar", function()
        self:SetCompact(not GuideFusionDB.isCompact)
    end, function(tooltip) tooltip:SetText(GuideFusionDB.isCompact and L.SHOW_SIDEBAR or L.HIDE_SIDEBAR) end)
    self.starButton = Theme.GlyphButton(frame, GLYPH, "star", function() self:ToggleFavorite(self.ref) end, function(tooltip)
        tooltip:SetText(ns.Favorites.Has(self.ref) and L.FAVORITE_REMOVE or L.FAVORITE_ADD)
    end)
    self.starButton:SetPoint("RIGHT", close, "LEFT", -CORNER_GAP, 0)
    self.starButton:SetFrameLevel(close:GetFrameLevel())
    self.compactButton:SetFrameLevel(close:GetFrameLevel())
    for _, button in ipairs({ close, self.starButton, self.compactButton }) do
        button.wash:SetTexture(Theme.Media("disc")) -- as round as the ground below
    end
    self.corner = CreateFrame("Frame", nil, frame)
    self.corner:SetHeight(CORNER_HEIGHT)
    self.corner:SetPoint("RIGHT", close, "RIGHT", CORNER_EDGE, 0)
    self.corner:SetFrameLevel(close:GetFrameLevel() - 1)
    Theme.Stretched(self.corner, "BACKGROUND", "disc", CORNER_COLOR, CORNER_HEIGHT / 2, 0.5)

    local pageLeft = RAIL_WIDTH + SIDE_WIDTH + WIDE
    self.pageTitle = Theme.Text(frame, "display", Theme.colors.bright)
    self.pageTitle:SetPoint("LEFT", frame, "TOPLEFT", pageLeft, -36)
    self.pageNote = Theme.Text(frame, "body", Theme.colors.muted)
    self.pageNote:SetPoint("LEFT", frame, "TOPLEFT", pageLeft, -61)
    self:CreateCounter()
    self.wishTabs = Theme.Tabs(frame, TAB_HEIGHT, TAB_PADDING, {
        { key = "any", text = L.WISH_any }, { key = "yes", text = L.WISH_yes }, { key = "no", text = L.WISH_no },
    }, function(wish)
        self.wish = wish
        self:ShowGuides()
    end)
    self.wishTabs.frame:SetPoint("TOPLEFT", pageLeft - TAB_PADDING, -PAGE_TOP + 8)
    self.levelFilter = self:CreateLevelFilter()
    self.goalSlider = ns.LevelRange.New(self.list.frame, BROWSE_WIDTH - WIDE * 2 - 4, ns.Composer.MAX_LEVEL, function(_, target)
        self.ideal.target = target
        self:ShowGuides()
    end, true)
    self.goalSlider.frame:Hide()
    self.levelFilter.frame:SetPoint("RIGHT", frame, "TOPLEFT", pageLeft + BROWSE_WIDTH - WIDE * 2 - 4, -48)

    local listLeft = RAIL_WIDTH + PADDING
    self.title = Theme.Text(frame, "title", Theme.colors.bright)
    self.titleBadge = Theme.Badge(frame)
    self.titleBadge:SetPoint("LEFT", frame, "TOPLEFT", listLeft, NAME_LINE)
    self.running = Theme.Text(frame, "small", Theme.colors.accent)
    self.running:SetPoint("LEFT", frame, "TOPLEFT", listLeft, SERIES_LINE)
    self.running:SetText(L.CURRENT_GUIDE)
    self.series = Theme.Text(frame, "small", Theme.colors.muted)
    self.editTitle = Theme.Text(frame, "small", Theme.colors.accent)
    self.editTitle:SetPoint("LEFT", frame, "TOPLEFT", listLeft, EDIT_LINE)
    self.editTitle:SetText(L.ADAPT_TITLE)

    self.viewTabs = Theme.Tabs(frame, HEADER_HEIGHT - 1, TAB_PADDING, {
        { key = "zone", text = L.VIEW_ZONE, icon = "chart" }, { key = "continent", text = L.VIEW_CONTINENT, icon = "land" },
        { key = "world", text = L.VIEW_WORLD, icon = "globe" }, { key = "tree", text = L.VIEW_TREE, icon = "branch" },
    }, function(view) self:SetView(view) end)
    self.viewTabs.frame:SetPoint("BOTTOMLEFT", self.canvas.frame, "TOPLEFT", GAP, 0)
    self.scopeTabs = Theme.Tabs(frame, HEADER_HEIGHT - 1, TAB_PADDING, {
        { key = "chapter", text = L.SCOPE_CHAPTER }, { key = "journey", text = L.SCOPE_JOURNEY, note = L.SCOPE_HINT },
    }, function(scope)
        local isWhole = scope == "journey"
        if isWhole ~= self.wholeJourney then
            self:SetScope(isWhole)
        end
    end)
    self.scopeTabs.frame:SetPoint("BOTTOMRIGHT", self.canvas.frame, "TOPRIGHT", -PADDING - (GLYPH + CORNER_GAP) * 3 - GAP, 0)
end

--- Leaves the editor. Changes are only given up after a question.
---@param onLeft fun()|nil  where to go then, back to the guide without
function Window:LeaveEditor(onLeft)
    if not self.panel.isLeaving then -- a double click must not answer the question
        self.afterEditor = onLeft
        self.panel:RequestLeave()
    end
end

--- What can be done with the shown guide as a whole, at the lower end of its column.
function Window:CreateFooter()
    local footer = CreateFrame("Frame", nil, self.frame)
    self.footer = footer
    footer:SetHeight(FOOTER_HEIGHT)
    footer:SetFrameLevel(self.frame:GetFrameLevel() + 8)
    local rule = Theme.Rule(footer)
    rule:SetPoint("TOPLEFT")
    rule:SetPoint("TOPRIGHT")
    self.startButton = Theme.Button(footer, BUTTON_WIDTH, function()
        if self.panel.route then
            self:StartRoute()
        elseif self:IsIdealPage() then
            self:CreateIdeal()
        elseif self.mode == "items" then
            self:DeleteItem()
        else
            self:StartGuide()
        end
    end)
    self.tabButton = Theme.Button(footer, BUTTON_WIDTH, function()
        if self.panel.route then
            self:StartRoute(true)
        else
            self:StartGuide(true)
        end
    end)
    self.tabButton.SetIcon("plus", L.TAB_START)
    self.routeButton = Theme.Button(footer, BUTTON_WIDTH, function() self:ShowMap() end)
    self.routeButton.SetLabel(L.SHOW_ROUTE)
    self.adaptButton = Theme.Button(footer, BUTTON_WIDTH, function() self:AdaptGuide() end)
    self.adaptButton.SetLabel(L.ADAPT)
    self.adaptButton.SetStyle("secondary", L.ADAPT_HINT)
    self.backButton = Theme.Button(footer, BUTTON_WIDTH, function() self:LeaveEditor(nil) end)
    self.backButton.SetLabel(L.BACK)
    self.backButton.SetStyle("secondary", L.BACK_HINT)
end

---@param view "zone"|"continent"|"world"|"tree"
function Window:SetView(view)
    self.view = view
    if view ~= "tree" then
        self.canvas:SetView(view)
    end
    self:RefreshControls()
    self:Render()
end

---@param step 1|-1  nearer or farther
function Window:Zoom(step)
    for i, view in ipairs(ZOOM) do
        if view == self.view then
            local following = ZOOM[i + step]
            if following then
                self:SetView(following)
            end
            return
        end
    end
end

--- One chapter or everything from here on. The shown place stays the same.
---@param isWhole boolean
function Window:SetScope(isWhole)
    self.wholeJourney = isWhole
    self:RefreshControls()
    if not self.ref then
        return
    end
    local node = self.journey and self.journey.nodes[(Journey.Locate(self.journey, self.time))]
    if not node then
        self:Open(self.ref, self.mode)
        return
    end
    local isDetached = self.isDetached
    local shown = self.journey.chapters[node.chapter].ref
    self:Open(shown, self.mode, { id = shown.id, step = node.step })
    self.isDetached = isDetached
end

---@return GFArea
function Window:Area()
    return GuideFusionDB.isCompact and "map" or AREAS[self.mode]
end

--- Shows the parts of the current area and puts the shared ones where they belong there.
function Window:Arrange()
    local area = self:Area()
    if area == self.area then
        return
    end
    self.area = area
    local isMap, isLibrary = area == "map" or area == "route", area == "library"
    local isSide, isRoute = isLibrary or area == "settings" or area == "news", area == "route"
    self.modeTabs.frame:SetShown(area ~= "map")
    self.brand:SetShown(area ~= "map")
    self.railGround:SetShown(area ~= "map")
    self.railRule:SetShown(area ~= "map")
    self.columnGround:SetShown(area ~= "map")
    self.columnRule:SetShown(area ~= "map")
    self.columnGround:SetWidth(isSide and SIDE_WIDTH or LIST_WIDTH)
    self.columnRule:SetPoint("TOPLEFT", RAIL_WIDTH + (isSide and SIDE_WIDTH or LIST_WIDTH), -1)
    self.detailRule:SetShown(isLibrary)
    self.sideFrame:SetShown(isSide)
    self.version:SetShown(area == "settings")
    for _, part in ipairs({ self.card, self.cardRule, self.playButton, self.slider, self.speedButton, self.legend,
        self.compactButton, self.viewTabs.frame }) do
        part:SetShown(isMap)
    end
    self.pageTitle:SetShown(isSide)
    self.pageNote:SetShown(isSide)
    self:RefreshCounter()
    self.title:SetShown(isRoute)
    self.titleBadge:SetShown(isRoute and self.titleBadge.hasLevels)
    self.list.frame:SetShown(isLibrary or isRoute)
    self.footer:SetShown(isLibrary or isRoute)
    if not isLibrary then
        self.detail:Hide()
    end
    if area ~= "settings" then
        self.settings:Hide()
    end
    if area ~= "news" and self.news then
        self.news.frame:Hide()
    end
    if area == "route" then
        self.footer:SetPoint("BOTTOMLEFT", RAIL_WIDTH + PADDING, 0)
        self.footer:SetWidth(LIST_WIDTH - PADDING * 2)
    elseif isLibrary then
        self.footer:SetPoint("BOTTOMLEFT", WINDOW_WIDTH - DETAIL_WIDTH + WIDE, 0)
        self.footer:SetWidth(DETAIL_WIDTH - WIDE * 2)
    end
    self:PlaceLists()
end

--- Name of the shown guide above its steps.
---@param name string
---@param ref GFGuideRef|nil
function Window:SetTitle(name, ref)
    Theme.SetGuide(self.title, self.titleBadge, name, LIST_WIDTH - PADDING * 2, ref)
    self.titleBadge.hasLevels = self.titleBadge:IsShown()
    self.titleBadge:SetShown(self.titleBadge.hasLevels and self.area == "route")
end

--- Recommendations can be narrowed down to those with or without dungeons.
---@return boolean
function Window:HasWishTabs()
    return self.area == "library" and self.mode == "guides" and self.category == "recommended" and self.query == ""
end

--- The list stands beside the map or in the library, where guides have tabs or a filter above them.
function Window:PlaceLists()
    local hasTabs = self:HasWishTabs()
    local place = self.area == "library" and (hasTabs and "tabs" or self.mode == "items" and "items" or "library") or self.area
    if place == self.listPlace then
        return
    end
    self.listPlace = place
    if self.area == "route" then
        self.list.frame:SetPoint("TOPLEFT", RAIL_WIDTH + 4, -LIST_TOP)
        self.footerHeight = nil -- the buttons say how much is left for the list
    elseif self.area == "library" then
        local top = PAGE_TOP + (hasTabs and TAB_HEIGHT or 0)
        self.list.frame:SetPoint("TOPLEFT", RAIL_WIDTH + SIDE_WIDTH + WIDE - 12, -top)
        self.list:Resize(BROWSE_WIDTH - WIDE * 2 + 28, WINDOW_HEIGHT - top - PADDING)
    end
    -- The search looks for guides, there are none among the quest items.
    local hasSearch = self.area == "library" and self.mode ~= "items"
    self.search:SetShown(hasSearch)
    local sideTop = PAGE_TOP + (hasSearch and 32 or 0)
    self.side.frame:SetPoint("TOPLEFT", 2, -sideTop)
end

--- Compact: only the map with the current goal, for use while questing.
---@param isCompact boolean
function Window:SetCompact(isCompact)
    if isCompact == (GuideFusionDB.isCompact == true) then
        return
    end
    if isCompact and self.panel.route then
        return -- the editor lives in the left column
    end
    GuideFusionDB.isCompact = isCompact or nil
    Placement.SetWidth(self.frame, isCompact and MAP_WIDTH or WINDOW_WIDTH)
    self:RefreshControls()
    if not isCompact then
        self:ShowList()
    end
end

--- Card below the map: what to do at the next goal.
function Window:CreateCard()
    local card = CreateFrame("Frame", nil, self.frame)
    card:SetSize(MAP_WIDTH, CARD_HEIGHT)
    card:SetPoint("TOPLEFT", self.canvas.frame, "BOTTOMLEFT")
    self.cardRule:SetPoint("TOPLEFT", card, "BOTTOMLEFT")
    card.medal = Theme.Medal(card)
    card.medal:SetPoint("LEFT", PADDING, 0)
    card.heading = Theme.Text(card, "heading", Theme.colors.bright)
    card.heading:SetPoint("TOPLEFT", CARD_LEFT, -14)
    card.place = Theme.Text(card, "small", Theme.colors.muted)
    card.place:SetPoint("LEFT", card.heading, "RIGHT", 10, 0)
    card.text = Theme.Text(card, "body", Theme.colors.text)
    card.text:SetPoint("TOPLEFT", CARD_LEFT, -36)
    Placement.Forward(card)
    card:SetScript("OnEnter", function()
        local node = self.goal and self.journey and self.journey.nodes[self.goal]
        if node then
            ns.Tip:SetOwner(card, "ANCHOR_TOP")
            Theme.AddNodeLines(ns.Tip, node)
            ns.Tip:Show()
        end
    end)
    card:SetScript("OnLeave", function() ns.Tip:Hide() end)
    local following = Theme.GlyphButton(card, 24, "expand", function() self:StepGoal(1) end,
        function(tooltip) tooltip:SetText(L.GOAL_NEXT) end)
    following:SetPoint("RIGHT", -PADDING + 4, 0)
    local before = Theme.GlyphButton(card, 24, "back", function() self:StepGoal(-1) end,
        function(tooltip) tooltip:SetText(L.GOAL_BACK) end)
    before:SetPoint("RIGHT", following, "LEFT", 0, 0)
    -- One place for what concerns this step: back to the current one, or out of the route.
    self.nowButton = Theme.Button(card, BUTTON_WIDTH, function() self:GoToActive() end)
    self.nowButton.SetLabel(L.NOW)
    self.removeButton = Theme.Button(card, BUTTON_WIDTH, function() self:RemoveGoal() end)
    self.removeButton.SetLabel(L.REMOVE)
    for _, button in ipairs({ self.nowButton, self.removeButton }) do
        button.SetStyle("secondary")
        button:SetPoint("RIGHT", before, "LEFT", -GAP, 0)
    end
    card.before = before
    self.card = card
end

--- Keeps the texts of the card clear of its buttons.
function Window:FitCard()
    local card = self.card
    card.text:SetWidth(self.cardWidth)
    card.place:SetWidth(math.max(1, self.cardWidth - math.ceil(card.heading:GetStringWidth()) - 10))
end

--- Fills the card with the next goal. Only acts when the goal changed.
---@param index number
---@param fraction number
function Window:ShowGoal(index, fraction)
    local goal = Journey.GoalAt(self.journey, index, fraction) or index
    if goal == self.goal then
        return
    end
    self.goal = goal
    local node, card = self.journey.nodes[goal], self.card
    local icon, color = Theme.Sign(node)
    card.medal:SetSign(34, icon, color)
    card.medal:Show()
    card.heading:SetText(Theme.SignText(node))
    card.place:SetText(L.STEP:format(Geo.MapName(node.map), node.step))
    card.text:SetText(Theme.OneLine(ns.Names.Translate(node.text or "")))
    self:FitCard()
end

function Window:ClearGoal()
    self.goal = nil
    self.card.medal:Hide()
    for _, text in ipairs({ self.card.heading, self.card.place, self.card.text }) do
        text:SetText("")
    end
end

--- Explains signs and lines, on the map it belongs to.
function Window:CreateLegend()
    local legend = Theme.GlyphButton(self.frame, 24, "legend", nil, function(tooltip)
        local r, g, b = unpack(Theme.colors.text)
        tooltip:SetText(L.SIGNS)
        for _, kind in ipairs(LEGEND_SIGNS) do
            tooltip:AddLine(Theme.InlineIcon(kind) .. "  " .. (kind == "dungeon" and L.DUNGEON or L["KIND_" .. kind]), r, g, b)
        end
        tooltip:AddLine(" ")
        tooltip:AddLine(L.LEGEND, unpack(Theme.colors.bright, 1, 3))
        for _, mode in ipairs(LEGEND) do
            tooltip:AddLine(L["MODE_" .. mode], unpack(Theme.modes[mode], 1, 3))
        end
        tooltip:AddLine(L.DASHED, unpack(Theme.colors.muted, 1, 3))
    end)
    legend:SetPoint("BOTTOMRIGHT", self.card, "TOPRIGHT", -10, 10)
    legend:SetFrameLevel(self.frame:GetFrameLevel() + LEGEND_LEVELS)
    local ground = Theme.Texture(legend, "BACKGROUND", nil, Theme.colors.shade)
    ground:SetAllPoints()
    self.legend = legend
end

--- Playback row: play, timeline, speed.
function Window:CreateControls()
    self.playButton = Theme.GlyphButton(self.frame, GLYPH, "play", function() self:TogglePlay() end,
        function(tooltip) tooltip:SetText(self.isPlaying and L.PAUSE or L.PLAY) end)
    self.playButton:SetPoint("LEFT", self.card, "BOTTOMLEFT", PADDING, -CONTROLS_HEIGHT / 2)
    self.playButton.icon:SetVertexColor(unpack(Theme.colors.accent))
    self.speedButton = Theme.GlyphButton(self.frame, GLYPH, nil, function()
        self.speed = nextValue(SPEEDS, self.speed)
        self:RefreshControls()
    end, function(tooltip) tooltip:SetText(L.SPEED) end)
    self.speedButton:SetPoint("RIGHT", self.card, "BOTTOMRIGHT", -PADDING, -CONTROLS_HEIGHT / 2)
    local slider = Theme.Slider(self.frame, SLIDER_WIDTH, function(value)
        if self.journey then
            self:Detach()
            self:Seek(value * self.journey.duration)
        end
    end)
    slider:SetPoint("LEFT", self.playButton, "RIGHT", GAP, 0)
    slider:EnableMouseWheel(true)
    slider:SetScript("OnMouseWheel", function(_, delta)
        if not Placement.OnWheel(delta) then
            self:StepGoal(delta > 0 and -1 or 1)
        end
    end)
    self.slider = slider
end

---@return boolean
function Window:IsActiveRef()
    local active = Sources.GetActive()
    return active ~= nil and self.ref ~= nil
        and active.sourceId == self.ref.sourceId and active.id == self.ref.id
end

function Window:RefreshControls()
    self:Arrange()
    self:PlaceLists()
    local area, isEditing, isActive = self.area, self.panel.route ~= nil, self:IsActiveRef()
    local isMap = area == "map" or area == "route"
    self.playButton.icon:SetTexture(Theme.Media(self.isPlaying and "pause" or "play"))
    self.speedButton.label:SetText(self.speed .. "x")
    self.viewTabs.Select(self.view)
    self.scopeTabs.Select(self.wholeJourney and "journey" or "chapter")
    self.modeTabs.Select(self.mode)
    self.wishTabs.frame:SetShown(self:HasWishTabs())
    self.wishTabs.Select(self.wish)
    self.levelFilter.frame:SetShown(area == "library" and self.mode == "guides" and not self:HasWishTabs()
        and not self:IsIdealPage())
    local showsTree = self.view == "tree" and self.journey ~= nil
    self.tree.frame:SetShown(isMap and showsTree)
    self.canvas.frame:SetShown(isMap and not showsTree)
    self.backButton:SetShown(area == "route" and isEditing)
    self.editTitle:SetShown(area == "route" and isEditing)
    self.scopeTabs.frame:SetShown(isMap and not isEditing)
    self:RefreshCorner(isMap, isEditing)
    local hint = isEditing and L.TAKE_OUT_HINT or L.TARGET_HINT
    self.canvas.menuHint, self.tree.menuHint = hint, hint

    local active = Sources.GetActive()
    local isAway = active ~= nil and self.journey ~= nil and not isEditing and not self.isCreating
        and (self.isDetached or not Settings.Get("follow") or not self:ActiveNode())
    self.nowButton:SetShown(isAway)
    self.removeButton:SetShown(isEditing and self.goal ~= nil)
    local edge = isAway and self.nowButton or isEditing and self.removeButton or self.card.before
    self.cardWidth = MAP_WIDTH - CARD_LEFT - CARD_ARROWS - PADDING
        - (edge ~= self.card.before and edge:GetWidth() + GAP or 0)
    self:FitCard()
    self:RefreshButtons(isEditing, isActive)
    if area == "library" then
        if self:IsIdealPage() then
            self.detail:Show(nil, nil, L.IDEAL_ABOUT)
        elseif self.mode == "items" then
            self.detail:Show(nil, nil, self:ItemText())
        elseif self.isLoading then
            self.detail:Wait(self.ref)
        else
            self.detail:Show(self.ref, self.journey)
        end
    end
    self:RefreshScan()
end

--- The buttons in the corner: list, star and cross, on a dark ground above a map.
---@param isMap boolean
---@param isEditing boolean
function Window:RefreshCorner(isMap, isEditing)
    local isOnGuide = isMap or self.area == "library" and self.mode ~= "items" and not self:IsIdealPage()
    local hasStar = isOnGuide and self.ref ~= nil and not isEditing and not self.isCreating
    self.starButton:SetShown(hasStar)
    if hasStar then
        local isFavorite = ns.Favorites.Has(self.ref)
        self.starButton.icon:SetTexture(Theme.Media(isFavorite and "star-on" or "star"))
        self.starButton.icon:SetVertexColor(unpack(isFavorite and Theme.colors.accent or Theme.colors.text))
    end
    self.compactButton:SetShown(isMap and not isEditing)
    self.compactButton:SetPoint("RIGHT", hasStar and self.starButton or self.closeButton, "LEFT", -CORNER_GAP, 0)
    local count = 1 + (hasStar and 1 or 0) + (self.compactButton:IsShown() and 1 or 0)
    self.corner:SetShown(isMap or hasStar)
    self.corner:SetWidth(count * GLYPH + (count - 1) * CORNER_GAP + CORNER_EDGE * 2)
end

--- Puts the buttons where they are on every page: the most important one fills the first row,
--- the others share the second.
function Window:PlaceButtons()
    ---@type table[]
    local others = {}
    ---@type table|nil
    local main
    for _, button in ipairs({ self.startButton, self.routeButton, self.backButton, self.adaptButton }) do
        if button:IsShown() then
            if main then
                others[#others + 1] = button
            else
                main = button
            end
        end
    end
    local room, y = self.footer:GetWidth(), #others > 0 and BUTTON_ROW / 2 or 0
    local height = FOOTER_HEIGHT + (#others > 0 and BUTTON_ROW or 0)
    self.footer:SetHeight(height)
    if main then
        main:SetPoint("LEFT", 0, y)
        main:SetWidth(room - (self.tabButton:IsShown() and self.tabButton:GetWidth() + GAP or 0))
    end
    self.tabButton:SetPoint("RIGHT", 0, y)
    local width = (room - GAP * (#others - 1)) / math.max(1, #others)
    for i, button in ipairs(others) do
        button:SetPoint("LEFT", (i - 1) * (width + GAP), -y)
        button:SetWidth(width)
    end
    if self.area == "route" and self.footerHeight ~= height then
        self.footerHeight = height
        self.list:Resize(LIST_WIDTH - 6, WINDOW_HEIGHT - LIST_TOP - height)
    end
end

--- Lines below the guide's name and the buttons for the guide. What is not possible right
--- now says why.
---@param isEditing boolean
---@param isActive boolean
function Window:RefreshButtons(isEditing, isActive)
    local isRoute, isLibrary = self.area == "route", self.area == "library"
    -- A guide just made comes without one from the list.
    local hasGuide = (isEditing or self.ref ~= nil) and not self.isCreating
    local isIdeal = not isEditing and self:IsIdealPage()
    local isItems = not isEditing and self.mode == "items" and isLibrary
    hasGuide = hasGuide and not isIdeal and not isItems
    local item = isItems and self:PickedItem()
    local canDelete = item and item.verdict == "useless" or false
    local isRunning = hasGuide and isActive and not isEditing
    self.running:SetShown(isRoute and isRunning)
    self.series:SetShown(isRoute and hasGuide)
    if not isEditing then
        self.series:SetText(self.ref and Theme.SeriesName(self.ref.group) or "")
    end
    local taken = isRunning and math.ceil(self.running:GetStringWidth()) + 10 or 0
    self.series:SetPoint("LEFT", self.frame, "TOPLEFT", RAIL_WIDTH + PADDING + taken, SERIES_LINE)
    self.series:SetWidth(LIST_WIDTH - PADDING * 2 - taken)

    local problem = isEditing and #self.panel.route.entries == 0 and L.ROUTE_EMPTY
        or self.isInCombat and L.IN_COMBAT or nil
    if isIdeal then
        problem = nil -- making a guide is possible at any time, starting it is not
    end
    self.startButton:SetShown(hasGuide and not isRunning or isIdeal and not self.isCreating or canDelete)
    self.startButton.SetLabel(isEditing and L.ROUTE_START or isIdeal and L.IDEAL_CREATE
        or canDelete and L.ITEM_DELETE or L.START_GUIDE)
    self.startButton.SetStyle(problem and "off" or canDelete and "secondary" or "primary", problem)
    -- Only where another guide would have to make room.
    local ref = hasGuide and (isEditing and ns.RouteAdapter.RefOf(self.panel.route, 1) or self.ref)
    self.tabButton:SetShown(ref and not isRunning and Sources.GetActive() ~= nil and not ns.Tabs.Has(ref) or false)
    problem = problem or #ns.Tabs.List() >= ns.Tabs.MAX and L.TAB_FULL:format(ns.Tabs.MAX) or nil
    self.tabButton.SetStyle(problem and "off" or "secondary", problem or L.TAB_START_HINT)
    self.routeButton:SetShown(hasGuide and isLibrary)
    self.routeButton.SetStyle(isRunning and "primary" or "secondary")
    self.adaptButton:SetShown(hasGuide and not isEditing and Sources.CanAdapt(self.ref))
    self:PlaceButtons()
end

--- Scrolls the steps to the shown one.
function Window:RevealGoal()
    local row = self.goalRows and self.goalRows[self.goal] or self.stationRow
    if row then
        self.list:Reveal(row)
    end
end

--- The route on the map, also of a guide that was picked in the library.
function Window:ShowMap()
    if self.journey then
        self:ShowStations()
        self:RevealGoal()
    elseif not self.isLoading then
        local active = Sources.GetActive()
        if active then
            self:Open(active)
        end
    end
end

--- Tells about a problem in the window. The chat keeps it for later.
---@param text string
function Window:Complain(text)
    ns.Notice.Fail(text)
end

--- Shows the window, also while it is just fading out.
function Window:Appear()
    if self.isClosing then
        self.isClosing = false
        Motion.Fade(self.frame, self.frame:GetAlpha(), Settings.Get("windowAlpha") / 100)
    else
        self.frame:Show()
    end
end

function Window:Toggle()
    if not self.frame then
        self:Create()
    end
    local frame = self.frame
    if frame:IsShown() and not self.isClosing then
        Settings.PlaySound("close")
        self.isClosing = true
        Motion.Fade(frame, frame:GetAlpha(), 0, Motion.HOVER, function() frame:Hide() end)
        return
    end
    Settings.PlaySound("open")
    self:Appear()
    if not self.panel.route then -- unsaved changes come first
        self:ShowStart()
    end
end

--- The page the window begins with: recommended guides, beside them the running one.
function Window:ShowStart()
    self.mode = "guides"
    self:SetCompact(false)
    self:ShowCategory("recommended")
    local active = Sources.GetActive()
    if active and not (self.ref and self.ref.id == active.id) then
        self:Open(active, "guides")
    end
end

---@return boolean
function Window:IsAtStart()
    return self.mode == "guides" and self.category == "recommended" and self.query == "" and not GuideFusionDB.isCompact
end

--- For buttons that promise the start page: from another page they lead there, otherwise
--- they open and close the window.
function Window:OpenStart()
    local isOpen = self.frame and self.frame:IsShown() and not self.isClosing
    if not isOpen or self:IsAtStart() or self.panel.route or self.isCreating then
        self:Toggle()
        return
    end
    Settings.PlaySound("tab")
    self.frame:Raise()
    self:ShowStart()
end

--- Opens the window and does something there once the running guide has been read.
---@param action fun()
function Window:OpenFor(action)
    if not self.frame then
        self:Create()
    end
    if not self.frame:IsShown() or self.isClosing then
        self:Appear()
        Settings.PlaySound("open")
    end
    self.frame:Raise()
    if self.panel.route or self.isCreating then
        return -- unsaved changes come first
    elseif self.isLoading then
        self.afterLoading = action
    else
        action()
    end
end

--- All recommendations, reached from the menu of the step window.
function Window:OpenRecommended()
    self:OpenFor(function()
        self:SetCompact(false)
        self.mode = "guides"
        self:ShowCategory("recommended")
    end)
end

--- Leads to making a guide without picking one.
function Window:OpenIdeal()
    self:OpenFor(function()
        self:SetCompact(false)
        self.mode = "guides"
        self:ShowCategory("ideal")
    end)
end

--- Leads straight to adapting the running guide.
function Window:OptimizeActive()
    self:OpenFor(function()
        local active = Sources.GetActive()
        if active then
            self.ref = active
            self:AdaptGuide()
        end
    end)
end

--- Opens the window at a step of the running guide.
---@param step number
function Window:ShowStep(step)
    if not self.frame then
        self:Create()
    end
    self:Appear()
    self.frame:Raise()
    local active = Sources.GetActive()
    if not active or self.panel.route or self.isCreating then
        return
    end
    for i, chapter in ipairs(self.journey and self.journey.chapters or {}) do
        local index = chapter.ref.id == active.id and Journey.NodeForStep(self.journey, i, step)
        if index then
            self:Visit(index)
            return
        end
    end
    self:Open(active, "stations", { id = active.id, step = step })
    self.isDetached = true
end

function Window:OnShow()
    if #Sources.Available() == 0 then
        self.canvas:SetMessage(L.SOURCE_MISSING)
        self:ShowGuides()
    elseif self.panel.route then
        self:PreviewRoute()
    elseif self.journey then
        self.isDetached = false
        self:ShowList()
        self:Render()
        self:Follow()
        self:FindWalks()
    else
        local active = Sources.GetActive()
        if active then
            self.expanded[active.group] = true
            self:Open(active, self.mode == "guides" and "guides" or nil)
        else
            local isEmpty = #Sources.GetGuides() == 0
            self.canvas:SetMessage(isEmpty and Sources.EmptyHint() or L.PICK_GUIDE)
            if isEmpty and ns.QuestData.IsAvailable() then
                self.category = "ideal" -- the only thing to do here
            end
            self:ShowGuides()
        end
    end
end

--- Reads a guide and shows it.
---@param ref GFGuideRef
---@param mode string|nil  view of the left column afterwards, the steps without
---@param place { id: string, step: number }|nil  where to begin, the current step without
function Window:Open(ref, mode, place)
    self:SetPlaying(false)
    self.isDetached = false
    Walks.Stop()
    self.canvas:SetNote("")
    self:ClearGoal()
    self.isLoading, self.afterLoading = true, nil
    self.ref, self.journey, self.time, self.stationIndex = ref, nil, 0, nil
    self.canvas:SetJourney(nil)
    self.tree:SetJourney(nil)
    self:SetTitle(ref.name, ref)
    self:RefreshControls()
    Sources.LoadChapters(ref, self.wholeJourney, function(chapter)
        self.canvas:SetMessage(L.LOADING:format(chapter))
    end, function(chapters, err)
        self:OnChaptersLoaded(chapters, err, mode or "stations", place)
    end)
end

---@param chapters GFChapter[]
---@param err string|nil
---@param mode string
---@param place { id: string, step: number }|nil
function Window:OnChaptersLoaded(chapters, err, mode, place)
    self.isLoading = false
    self:ShowChapters(chapters, err, mode, place)
    local action = self.afterLoading
    self.afterLoading = nil
    if action then
        action()
    end
end

---@param chapters GFChapter[]
---@param err string|nil
---@param mode string
---@param place { id: string, step: number }|nil
function Window:ShowChapters(chapters, err, mode, place)
    if err then
        self:Complain(L.READ_FAILED:format(err))
    end
    local journey = Journey.Build(chapters, Geo.MapName)
    if #journey.nodes == 0 then
        self.canvas:SetMessage(err and L.READ_FAILED:format(self.ref.name) or L.NO_ROUTE)
        self.mode = mode == "stations" and "guides" or mode
        self:ShowList()
        return
    end
    -- Start where the player currently is, if this is the active guide.
    self.journey = journey
    local active = self:ActiveNode()
    local start = active
    for i, chapter in ipairs(place and journey.chapters or {}) do
        if chapter.ref.id == place.id then
            start = Journey.NodeForStep(journey, i, place.step) or start
        end
    end
    self.time = start and journey.timeline[start] or 0
    self.followedRef = active and self.ref or nil
    self:ShowJourney(journey)
    self.mode = mode
    self:ShowList()
end

--- Hands a journey to map and tree.
---@param journey GFJourney|nil
function Window:ShowJourney(journey)
    if journey and #journey.nodes == 0 then
        journey = nil
    end
    self.canvas:SetMessage(nil)
    self.journey = journey
    self.canvas:SetJourney(journey)
    self.tree:SetJourney(journey)
    if journey then
        self:RefreshControls()
        self:Render()
        self:FindWalks()
    else
        Walks.Stop()
    end
end

--- Replaces straight legs by real walking paths in the background.
function Window:FindWalks()
    local journey = self.journey
    if not journey then
        return
    end
    Walks.Route(journey, function()
        return (Journey.Locate(journey, self.time))
    end, function(done, total, pathless)
        self.hasNewWalks = true
        if done < total then
            self.canvas:SetNote(L.WALKS_PROGRESS:format(done, total))
        else
            self.canvas:SetNote(pathless > 0 and L.WALKS_PATHLESS:format(pathless) or "")
            self:ShowWalks()
        end
    end)
end

--- Draws newly found paths. Longer paths change the timing, the position stays.
function Window:ShowWalks()
    local journey = self.journey
    self.hasNewWalks, self.walkAge = false, 0
    if not journey then
        return
    end
    local index, fraction = Journey.Locate(journey, self.time)
    Journey.Retime(journey)
    self.detail:Invalidate()
    if self.area == "library" then
        self.detail:Show(self.ref, journey)
    end
    local reached = journey.timeline[index]
    local following = journey.timeline[index + 1] or reached
    self.time = reached + (following - reached) * fraction
    self.canvas:Invalidate()
    self:Render()
end

---@param isBeside boolean|nil  in a new tab, the running guide keeps its own
function Window:StartGuide(isBeside)
    if not self.ref or self:IsActiveRef() then
        return
    end
    local ref, err = Sources.Adopt(self.ref)
    local ok = false
    if ref then
        self.ref = ref
        ok, err = (isBeside and ns.Tabs.Open or Sources.Activate)(ref)
    end
    if ok then
        Settings.PlaySound("start")
        self.expanded[self.ref.group] = true
        self.mode, self.isDetached = "stations", false
        self:ShowStations()
        self:Follow()
    else
        self:Complain(tostring(err))
    end
    self:RefreshControls()
end

--- Place of the running guide's current step in the shown journey.
---@return number|nil nodeIndex
function Window:ActiveNode()
    local active, step = Sources.GetActive()
    if not (active and step and self.journey) then
        return nil
    end
    for i, chapter in ipairs(self.journey.chapters) do
        if chapter.ref.id == active.id then
            return Journey.NodeForStep(self.journey, i, step)
        end
    end
    return nil
end

--- Moves on with the player. Browsing other places and the playback stay undisturbed.
function Window:Follow()
    if self.frame and self.frame:IsShown() then
        self:RefreshCurrent()
    end
    if not (Settings.Get("follow") and self.frame and self.frame:IsShown())
        or self.isDetached or self.isPlaying or self.panel.route or self.isCreating then
        return
    end
    local index = self:ActiveNode()
    if index then
        self:SeekToNode(index)
        self.followedRef = self.ref
        return
    end
    -- The guide went on to its next chapter.
    local active = Sources.GetActive()
    if active and self.journey and self.ref and self.followedRef == self.ref then
        self:Open(active, self.mode)
    end
end

--- Back to the running guide and its current step.
function Window:GoToActive()
    self:SetPlaying(false)
    self.isDetached = false
    local index, active = self:ActiveNode(), Sources.GetActive()
    if index then
        self:SeekToNode(index)
        self.followedRef = self.ref
        self:RefreshControls()
    elseif active then
        self:Open(active, self.mode)
    end
end

--- The player looks around: the window stops following until told otherwise.
function Window:Detach()
    if not self.isDetached then
        self.isDetached = true
        self:RefreshControls()
    end
end

--- Goes to a place the player picked.
---@param index number
function Window:Visit(index)
    self:Detach()
    self:SeekToNode(index)
end

---@param direction 1|-1
function Window:StepGoal(direction)
    local nodes = self.journey and self.journey.nodes
    local index = self.goal
    if not (nodes and index) then
        return
    end
    repeat
        index = index + direction
    until not nodes[index] or nodes[index].kind ~= "path"
    if nodes[index] then
        self:Visit(index)
    end
end

---@param isPlaying boolean
function Window:SetPlaying(isPlaying)
    self.isPlaying = isPlaying and self.journey ~= nil
    self:RefreshControls()
end

function Window:TogglePlay()
    if self.journey and not self.isPlaying and self.time >= self.journey.duration then
        self.time = 0
    end
    self:Detach()
    self:SetPlaying(not self.isPlaying)
end

---@param time number
function Window:Seek(time)
    self.time = time
    self:Render()
end

---@param index number
function Window:SeekToNode(index)
    if self.journey then
        self:Seek(self.journey.timeline[index])
    end
end

---@param elapsed number
function Window:OnUpdate(elapsed)
    self.walkAge = (self.walkAge or 0) + elapsed
    -- The small map of the library waits for all paths, or it would change again and again.
    if self.hasNewWalks and self.area ~= "library" and self.walkAge >= WALK_REFRESH_SECONDS then
        self:ShowWalks()
    end
    if not (self.isPlaying and self.journey) then
        return
    end
    self.time = math.min(self.journey.duration, self.time + elapsed * self.speed)
    self:Render()
    if self.time >= self.journey.duration then
        self:SetPlaying(false)
    end
end

--- Draws the current playback position.
function Window:Render()
    local journey = self.journey
    if not journey then
        return
    end
    local index, fraction = Journey.Locate(journey, self.time)
    if self.view == "tree" then
        self.tree:Update(index, fraction)
    else
        self.canvas:Update(index, fraction)
    end
    local lastGoal = self.goal
    self:ShowGoal(index, fraction)
    self.slider:SetValue(journey.duration > 0 and self.time / journey.duration or 0)

    local stationIndex = Journey.StationAt(journey, index)
    local hasNewStation = stationIndex ~= self.stationIndex
    if hasNewStation then
        self.stationIndex = stationIndex
        local station = stationIndex and journey.stations[stationIndex]
        if station and not self.panel.route then
            local chapter = journey.chapters[station.chapter]
            self:SetTitle(chapter.name, chapter.ref)
        end
    end
    if self.mode == "stations" and (hasNewStation or self.goal ~= lastGoal) then
        self:ShowStations()
        self:RevealGoal()
    end
end
