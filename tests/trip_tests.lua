-- Size, compact view, settings, and the way ahead on minimap and world map.
local S, T, O, W, P = GF.Settings, GF.Trip, GF.RouteOverlay, GF.MainWindow, GF.Placement
local source = GF.Sources.Get("restedxp")
GuideFusionDB = {}
for _, f in ipairs(ALL_FRAMES) do if f.scripts.OnEvent then f.scripts.OnEvent(f, "ADDON_LOADED", "GuideFusion") end end
local clock = 0
GetTime = function() return clock end
GetPlayerFacing = function() return 0 end
RXPNS.LoadGuide = function(_, guide)
    RXPNS.currentGuide = RXPNS.ProcessGuideTable(RXPNS:FetchGuide(guide))
    RXPCData.guideProgress = {}
    MESSAGES.RXP_GUIDE_LOADED()
end
RXPNS.GetGuideProgress = function() return STEP or 1 end

-- clipping
local from, to = GF.RoutePainter.ClipToCircle(-20, 0, 20, 0, 10)
assert(math.abs(from - 0.25) < 1e-9 and math.abs(to - 0.75) < 1e-9)
assert(GF.RoutePainter.ClipToCircle(-20, 11, 20, 11, 10) == nil and GF.RoutePainter.ClipToCircle(0, 0, 0, 0, 10) == nil)
from, to = GF.RoutePainter.ClipToBox(-20, 5, 20, 5, 10, 10)
assert(from == 0.25 and to == 0.75 and GF.RoutePainter.ClipToBox(-20, 11, 20, 11, 10, 10) == nil)
assert(select(2, GF.RoutePainter.ClipToBox(0, 0, 5, 5, 10, 10)) == 1)

GuideFusion_Toggle() RunTimers()
local frame = W.frame
-- scaling keeps the upper left corner and stays inside the limits
P.SetScale(frame, 1)
local left, top = frame:GetLeft(), frame:GetTop()
P.SetScale(frame, 1.25)
assert(math.abs(frame:GetLeft() * 1.25 - left) < 0.01 and math.abs(frame:GetTop() * 1.25 - top) < 0.01)
P.SetScale(frame, 9) assert(frame:GetScale() == 1.6)
P.SetScale(frame, 0) assert(frame:GetScale() == 0.5 and GuideFusionDB.scale == 0.5)
MOCK_CONTROL = true frame.scripts.OnMouseWheel(frame, 1) MOCK_CONTROL = false
assert(math.abs(frame:GetScale() - 0.55) < 1e-9)
frame.scripts.OnMouseWheel(frame, 1) assert(math.abs(frame:GetScale() - 0.55) < 1e-9)
P.SetScale(frame, 1)

-- opening always leads to the start page, whatever was shown last
do
    local function atStart() return W.frame:IsShown() and W.mode == "guides" and W.category == "recommended" and W.query == "" and W.list.frame:IsShown() end
    local function openButton() GF.StepWindow.frame.open:Click() M_wait() RunTimers() end
    M_wait = function() for _ = 1, 40 do GF.Motion.Update(0.05) end end
    if not GF.StepWindow.frame then GF.StepWindow.Create() end
    assert(atStart(), W.mode)
    for _, go in ipairs({ function() W:ShowSettings() end, function() W:ShowStations() end, function() W:ShowCategory("all") end, function() W:ShowDungeons() end, function() W:SetCompact(true) end }) do
        go() RunTimers() openButton() assert(atStart() and not GuideFusionDB.isCompact, W.mode)
        go() GuideFusion_Toggle() M_wait() assert(not W.frame:IsShown()) openButton() assert(atStart(), W.mode)
    end
    openButton() assert(not W.frame:IsShown(), "a second click closes it") openButton() assert(atStart())
    M_wait = nil
end
-- compact view: narrower, the map stays where it is
W:ShowStations() local width, mapLeft = frame:GetWidth(), frame:GetLeft() + frame:GetWidth()
W:SetCompact(true)
assert(frame:GetWidth() < width and not W.list.frame:IsShown() and GuideFusionDB.isCompact)
assert(math.abs(frame:GetLeft() + frame:GetWidth() - mapLeft) < 0.01, "the map jumps")
W:ToggleSettings()
assert(GF.VERSION ~= "?" and W.version:IsVisible() and W.version.text == GF.L.VERSION:format(GF.VERSION))
assert(not GuideFusionDB.isCompact and W.mode == "settings" and frame:GetWidth() == width and W.sideFrame:IsShown())
-- every page opens, every setting has texts, a control and a way back
assert(W.settings.frame:IsShown() and W.pageTitle:IsShown() and not W.title:IsShown())
for _, page in ipairs(S.PAGES) do
    local row for _, r in ipairs(W.side.rows) do if r.text == GF.L["PAGE_" .. page.key] then row = r end end
    row.onClick() assert(W.settings.current == page)
    for _, item in ipairs(page.items) do
        assert(GF.L["SET_" .. item.key], item.key)
        for _, choice in ipairs(item.choices or {}) do assert(GF.L["CHOICE_" .. choice], choice) S.Set(item.key, choice) assert(S.Get(item.key) == choice) end
        if item.kind == "switch" then S.Set(item.key, not item.default) assert(S.Get(item.key) ~= item.default) end
        if item.kind == "number" then S.Set(item.key, 9999) assert(S.Get(item.key) == item.max) end
    end
    -- everything fits on the page and every heading has a text
    local body = W.settings.pages[page.key]
    assert(body.needed <= W.settings.height, page.key .. " is too long: " .. body.needed)
    assert(GF.L["AREA_" .. page.area])
    for _, group in ipairs(page.groups) do
        assert(rawget(GF.L, "GROUP_" .. group.key) or GF.L["GROUP_" .. group.key], group.key)
        for _, item in ipairs(group.items) do assert(item.kind ~= "action" or GF.L["DO_" .. item.key], item.key) end
    end
    -- each tab shows its own part, one at a time
    for i, tab in ipairs(page.tabs or {}) do
        assert(rawget(GF.L, "TAB_" .. tab.key) or GF.L["TAB_" .. tab.key] ~= "TAB_" .. tab.key, tab.key)
        if i == 1 then assert(body.sheets[tab.key]:IsShown(), "opens at the first") end
        body.tabs.buttons[tab.key]:Click() assert(body.tabs.buttons[tab.key].isSelected)
        for key, sheet in pairs(body.sheets) do assert(sheet:IsShown() == (key == tab.key), key) end
    end
    if page.key == "route" then S.Set("lineStyle", "dots") S.Set("lineStyle", "line") end
    W.settings.reset:Click()
    for _, item in ipairs(page.items) do assert(S.Get(item.key) == item.default, item.key) end
end
S.Set("motion", false)
-- what depends on something else says so, over several levels
local function settingOf(key) for _, p in ipairs(S.PAGES) do for _, i in ipairs(p.items) do if i.key == key then return i end end end end
assert(S.Obstacle(settingOf("trackerList")) == nil and S.Obstacle(settingOf("trackerNext")) == "trackerView")
S.Set("tracker", false) assert(S.Obstacle(settingOf("trackerList")) == "tracker") S.Set("tracker", true)
-- one way back, in the place of the tabs
assert(W.modeTabs.buttons.settings.isSelected and not W.backButton:IsShown() and not W.card:IsShown() and not W.canvas.frame:IsShown())
do -- the preview shows another way for each setting of the ways
    W:ShowSettings(GF.Settings.PAGES[1])
    local draw, before, drawn = GF.RoutePainter.DrawLines, GF.Settings.Get("wayStyle"), {}
    GF.RoutePainter.DrawLines = function(painter, paths, ...) drawn[GF.Settings.Get("wayStyle")] = paths return draw(painter, paths, ...) end
    for _, style in ipairs({ "roads", "fast" }) do GF.Settings.Set("wayStyle", style) W:ShowSettings(GF.Settings.PAGES[1]) end
    GF.RoutePainter.DrawLines = draw GF.Settings.Set("wayStyle", before)
    local function length(paths) local sum = 0 for _, p in ipairs(paths) do for i = 2, p.n do sum = sum + math.sqrt((p.xs[i] - p.xs[i - 1]) ^ 2 + (p.ys[i] - p.ys[i - 1]) ^ 2) end end return sum end
    assert(length(drawn.fast) < 0.95 * length(drawn.roads), "the preview is the same for both ways")
    for i = 1, 2 do local a, b = drawn.fast[i], drawn.roads[i] assert(math.abs(a.xs[a.n] - b.xs[b.n]) < 0.01 and math.abs(a.ys[a.n] - b.ys[b.n]) < 0.01) end
end
-- long explanations go on in the next line, beside the control, and every page still fits
for _, page in ipairs(GF.Settings.PAGES) do
    W:ShowSettings(page)
    assert(W.settings.pages[page.key].needed <= W.settings.height, page.key .. " is too long: " .. W.settings.pages[page.key].needed)
end
W:ToggleSettings() assert(W.mode ~= "settings" and not W.version:IsVisible() and not W.settings.frame:IsShown() and W.title:IsShown())
assert(not W.modeTabs.buttons.settings.isSelected and W.card:IsShown() and W.slider:IsShown() and W.canvas.frame:IsShown())

-- the way ahead
O.Create()
local start for _, ref in ipairs(source.GetGuides()) do if ref.name:find("06%-10 Durotar") or ref.handle.name:find("^0?6%-10") then start = ref end end
if not start then for _, r in ipairs(source.GetGuides()) do print(r.name, r.handle.name) end end
W:Open(start) RunTimers()
if not W.journey then error("not read") end local nodes = W.journey.nodes
STEP = nodes[30].step
source.Activate(start) RunTimers()
local goal for i, n in ipairs(nodes) do if n.step >= STEP then goal = i break end end
local first = nodes[goal]
while first.mode ~= "walk" do goal = goal + 1 first = nodes[goal] end
STEP = first.step
local hbd = LibStub("HereBeDragons-2.0")
PLAYER_AT = { first.wx + 120, first.wy + 60, first.instance }
hbd.GetPlayerWorldPosition = function() return PLAYER_AT[1], PLAYER_AT[2], PLAYER_AT[3] end
clock = clock + 10 T.Look() RunTimers()
assert(#T.legs > 1 and T.legs[1].isCurrent, "no way to the goal")
local points = T.legs[1].points
assert(points[1].wx == PLAYER_AT[1] and math.abs(points[#points].wx - first.wx) < 0.01)
print(("  way ahead: %d legs, %d points to the goal"):format(#T.legs, #points))
O.DrawMinimap()
local function drawn(parent) local n = 0 for _, l in ipairs(ALL_LINES) do if l.parent.parent == parent and l.shown then n = n + 1 assert(l.sx and l.ex) end end return n end
local count = drawn(Minimap)
assert(count > 0, "nothing on the minimap")
for _, l in ipairs(ALL_LINES) do if l.parent.parent == Minimap and l.shown then
    assert(l.sx ^ 2 + l.sy ^ 2 <= 70 ^ 2 and l.ex ^ 2 + l.ey ^ 2 <= 70 ^ 2, "line outside the minimap") end end
-- the goal is west and south of... the player, as on the real minimap
WorldMapFrame.shown = true
local canvas = WorldMapFrame.ScrollContainer.Child
O.DrawWorldMap()
assert(drawn(canvas) > 0, "nothing on the world map")
-- above the explored parts of the map (level 2001), below the player's arrow
do
    local function signs() local n, low = 0, math.huge for _, f in ipairs(ALL_FRAMES) do
        if f.stop and f.shown and f.parent.parent == canvas then n, low = n + 1, math.min(low, f.level) end end return n, low end
    local n, low = signs() assert(n > 0 and low > 2001, n .. " signs, lowest at " .. low)
    WorldMapFrame.GetPinFrameLevelsManager = function() return { GetFrameLevelStart = function(_, kind) assert(kind == "PIN_FRAME_LEVEL_AREA_POI") return 2300 end } end
    S.Set("worldSize", 110) O.DrawWorldMap() n, low = signs() assert(n > 0 and low > 2300 and low < 2310)
    WorldMapFrame.GetPinFrameLevelsManager = nil S.Set("worldSize", 100) O.DrawWorldMap()
end
do -- paused the world map is empty as well, only the way to the corpse stays
    local lines = drawn(canvas) assert(lines > 0)
    GF.StepWindow.isSmall = true O.DrawWorldMap() assert(drawn(canvas) == 0, "the world map still shows the way")
    local corpse = T.corpse T.corpse = {} O.DrawWorldMap() assert(drawn(canvas) > 0) T.corpse = corpse
    GF.StepWindow.isSmall = false O.DrawWorldMap() assert(drawn(canvas) == lines, "the way does not come back")
end
S.Set("worldRoute", false) RunTimers() O.DrawWorldMap() assert(drawn(canvas) == 0)
S.Set("minimapRoute", false) RunTimers() O.DrawMinimap() assert(drawn(Minimap) == 0)
S.Set("arrow", false) RunTimers() assert(#T.legs == 0) S.Set("arrow", true)
S.Set("minimapRoute", true) RunTimers()
assert(#T.legs > 1)
-- walking along shortens the way, straying finds a new one, instances hide it
local before = T.legs[1].points
PLAYER_AT = { before[2].wx, before[2].wy, PLAYER_AT[3] } clock = clock + 10
T.Look() RunTimers()
PLAYER_AT = { first.wx - 200, first.wy - 150, PLAYER_AT[3] } clock = clock + 10
T.Look() RunTimers()
assert(T.legs[1].isCurrent and T.legs[1].points[1].wx == PLAYER_AT[1])
hbd.GetPlayerWorldPosition = function() return nil end
T.Look() O.DrawMinimap() assert(#T.legs == 0 and drawn(Minimap) == 0)

-- the window follows, but not while playing or when switched off
W:Open(start) RunTimers()
local target = nodes[60].step
STEP = target MESSAGES.RXP_STEP_ACTIVATED() RunTimers()
assert(W.time == W.journey.timeline[W:ActiveNode()] and W.journey.nodes[W:ActiveNode()].step >= target)
S.Set("follow", false) RunTimers()
local held = W.time
STEP = nodes[90].step MESSAGES.RXP_STEP_ACTIVATED() RunTimers() assert(W.time == held)
S.Set("follow", true) W:SetPlaying(true) MESSAGES.RXP_STEP_ACTIVATED() RunTimers() assert(W.time == held)
W:SetPlaying(false) MESSAGES.RXP_STEP_ACTIVATED() RunTimers() assert(W.time ~= held)
-- next chapter
local following = source.GetNext(start)
STEP = 1 source.Activate(following) MESSAGES.RXP_STEP_ACTIVATED() RunTimers()
assert(W.ref.id == following.id, "window stays in the old chapter")

-- looking around stops following, the button brings back
W.canvas.onNodeClick(3)
assert(W.isDetached and W.nowButton:IsShown())
held = W.time
MESSAGES.RXP_STEP_ACTIVATED() RunTimers() assert(W.time == held)
W.nowButton:Click()
assert(not W.isDetached and not W.nowButton:IsShown() and W.time ~= held)
-- timeline wheel, zoom by wheel and right click
W.slider.scripts.OnMouseWheel(W.slider, -1) assert(W.isDetached)
W:SetView("zone")
local map = W.canvas.frame
map.scripts.OnMouseUp(map, "RightButton") assert(W.view == "continent")
map.scripts.OnMouseWheel(map, -1) assert(W.view == "world")
map.scripts.OnMouseWheel(map, -1) assert(W.view == "world")
map.scripts.OnMouseWheel(map, 1) map.scripts.OnMouseWheel(map, 1) assert(W.view == "zone")
-- the character on the map
local spot = W.journey.nodes[W.goal]
hbd.GetPlayerWorldPosition = function() return spot.wx, spot.wy, spot.instance end
W.canvas:UpdatePlayer() assert(W.canvas.player:IsShown())
hbd.GetPlayerWorldPosition = function() return nil end
W.canvas:UpdatePlayer() assert(not W.canvas.player:IsShown())
-- picking guides keeps the list and its scroll position
W:ShowCategory("all") RunTimers()
for _, g in ipairs(GF.DungeonIndex.Groups(source.GetGuides())) do W.expanded[g.name] = true end
W:ShowGuides()
local picked for _, row in ipairs(W.list.rows) do if row.text == start.name and not row.isGroup then picked = row end end
W.list:ScrollTo(2) local offset = W.list.offset
picked.onClick() RunTimers()
assert(W.mode == "guides" and W.ref.id == start.id and W.list.offset == offset)
W.modeTabs.buttons.stations:Click() W.modeTabs.buttons.guides:Click() assert(W.list.offset == offset)
-- one chapter or everything keeps the shown place
W.modeTabs.buttons.stations:Click()
W:SeekToNode(20)
local shownNode = W.journey.nodes[20]
W.scopeTabs.buttons.journey:Click() RunTimers()
assert(W.mode == "stations" and #W.journey.chapters > 1)
local index = GF.Journey.Locate(W.journey, W.time)
assert(W.journey.nodes[index].step == shownNode.step)
W.scopeTabs.buttons.chapter:Click() RunTimers()
-- long hints take several lines, the bar can be dragged
local rows = { { text = ("long hint "):rep(12), isHint = true } }
for i = 1, 80 do rows[#rows + 1] = { text = "row " .. i, onClick = function() end } end
W.list:SetRows(rows, "test")
assert(W.list.slotOf[2] > 2 and #W.list.slots > #rows and W.list.bar.frame:IsShown())
local bar = W.list.bar.frame
MOCK_Y = 500 bar.scripts.OnMouseDown(bar) MOCK_Y = -5000 bar.scripts.OnUpdate(bar) bar.scripts.OnMouseUp(bar)
assert(W.list.offset == #W.list.slots - W.list.visible)
-- with a version of RestedXP that does not match there is a message, no error
local rxp = RXP RXP = {}
W.frame:Hide() W.journey = nil W.frame:Show()
assert(W.canvas.message.text == GF.L.SOURCE_MISSING and #W.list.rows == 1)
RXP = rxp

-- rounded corners keep both ends, bows end at their places
local Shape = GF.Shape
local corner = { { wx = 0, wy = 0, instance = 1 }, { wx = 100, wy = 0, instance = 1 }, { wx = 100, wy = 100, instance = 1 } }
local round = Shape.Round(corner, 20)
assert(#round > 4 and round[1] == corner[1] and round[#round] == corner[3] and Shape.Round(corner, 20) == round)
for _, p in ipairs(round) do assert(p.wx <= 100 and p.wy >= 0 and p.wx - p.wy <= 100) end
local bow = Shape.Bow(corner[1], corner[3])
assert(bow[1].wx == 0 and math.abs(bow[#bow].wy - 100) < 1e-9)
assert(math.abs(Shape.PointOnBow(corner[1], corner[3], 0.5).wx - bow[11].wx) < 1e-9)
-- all styles draw something and leave nothing behind
local painter = GF.RoutePainter.New(CreateFrame("Frame", nil, UIParent))
local path = { xs = { -50, 50 }, ys = { 0, 0 }, n = 2, mode = "walk", isCurrent = true }
local function visible() local n = 0 for _, r in ipairs(painter.frame.regions or {}) do if r.shown then n = n + 1 end end return n end
for _, style in ipairs({ "line", "dots", "sparkle" }) do
    S.Set("lineStyle", style)
    local look = GF.RoutePainter.Look()
    painter:DrawLines({ path }, 1, look, { radius = 60 }) painter:DrawMarks({ path }, 1, look, { radius = 60 }, 1)
    assert(visible() > 2, style)
    painter:DrawLines({}, 0, look, { radius = 60 }) painter:DrawMarks({}, 0, look, { radius = 60 }, 1)
    assert(visible() == 0, style)
end
S.Set("lineStyle", "line")

-- arrow: points along the way, turns with the character
W:Open(start) RunTimers()
STEP = first.step source.Activate(start) RunTimers()
PLAYER_AT = { first.wx + 120, first.wy + 60, first.instance }
hbd.GetPlayerWorldPosition = function() return PLAYER_AT[1], PLAYER_AT[2], PLAYER_AT[3] end
clock = clock + 10 T.Look() RunTimers()
local A = GF.Arrow A.Create() A.Update(true)
assert(A.frame:IsShown() and A.frame.arrow:IsShown() and A.frame.goal.text ~= "" and A.frame.way.text:find("yd"))
local aim, yards, isStraight = T.Aim(T.PlayerPoint())
assert(not isStraight and yards >= 134 - 1, yards)
assert(math.abs(A.frame.arrow.rotation - math.atan2(aim.wx - PLAYER_AT[1], aim.wy - PLAYER_AT[2])) < 1e-9)
GetPlayerFacing = function() return 1 end local turned = A.frame.arrow.rotation A.Update()
assert(math.abs(turned - 1 - A.frame.arrow.rotation) < 1e-9) GetPlayerFacing = function() return 0 end
-- the arrow glides: small steps towards the goal, never past it, the short way round
do
    A.Update() local from = A.frame.arrow.rotation GetPlayerFacing = function() return 3 end
    local last = from for i = 1, 60 do A.Update(false, 1 / 60) local now = A.frame.arrow.rotation
        assert(now <= last + 1e-9 and now >= from - 3 - 1e-9 and last - now < 1, "jumps or swings over") last = now end
    assert(math.abs(last - (from - 3)) < 1e-3) GetPlayerFacing = function() return 0 end A.Update()
    -- walking along the way between two measurements: the direction stays calm
    local leg = T.legs[1] local a, b = leg.points[2], leg.points[3]
    if b then
        local old, x, y = PLAYER_AT, a.wx, a.wy
        PLAYER_AT = { x, y, a.instance } local first = T.Aim(T.PlayerPoint())
        local long = math.sqrt((b.wx - x) ^ 2 + (b.wy - y) ^ 2) local share = math.min(1, 2 / long)
        PLAYER_AT = { x + (b.wx - x) * share, y + (b.wy - y) * share, a.instance }
        local _, before = T.Aim({ wx = x, wy = y, instance = a.instance }) local _, after = T.Aim(T.PlayerPoint())
        assert(first and after <= before + 1e-6, "walks ahead and gets farther away") PLAYER_AT = old
    end
end
-- beside the way, the arrow and the line lead on along it instead of straight across to it
do
    local old, find = PLAYER_AT, GF.Router.Find
    local target = { wx = old[1] + 400, wy = old[2], instance = old[3], title = "Along", mode = "walk", kind = "travel", step = 1, chapter = 1 }
    GF.Router.Find = function(from, to, callback) C_Timer.After(0, function() callback({ from, to }, 1, 400) end) return function() end end
    clock = clock + 10 T.SetTarget(target) RunTimers()
    for _, yards in ipairs({ 5, 12, 24 }) do
        PLAYER_AT = { old[1] + 100, old[2] + yards, old[3] } clock = clock + 1 T.Look()
        local spot = T.Aim(T.PlayerPoint())
        assert(math.deg(math.atan2(yards - (spot.wy - old[2]), spot.wx - PLAYER_AT[1])) < 30, "the arrow points across at " .. yards)
        local join = T.legs[1].points[2] assert(join.wx - PLAYER_AT[1] >= yards - 1e-6, "the line runs straight across")
    end
    local searches = 0 GF.Router.Find = function() searches = searches + 1 return function() end end
    PLAYER_AT = { old[1] + 140, old[2] + 30, old[3] } clock = clock + 10 T.Look() assert(searches == 1, "keeps a way the player has left")
    GF.Router.Find = find PLAYER_AT = old clock = clock + 10 T.SetTarget(nil) RunTimers() T.Look() RunTimers()
end
-- the crystal never changes its colour; the simple arrow is blue, or amber and red when the direction is off
do
    local color local own = A.frame.arrow.SetVertexColor
    A.frame.arrow.SetVertexColor = function(self, r, g, b) color = { r, g, b } return own(self, r, g, b) end
    A.Update() local straight = A.frame.arrow.rotation
    local function at(off) GetPlayerFacing = function() return straight + off end A.Update() return color end
    local accent = GF.Theme.colors.accent
    local function isBlue(c) return c[1] == accent[1] and c[2] == accent[2] and c[3] == accent[3] end
    for _, off in ipairs({ 0, 1, math.pi }) do local c = at(off) assert(c[1] == 1 and c[2] == 1 and c[3] == 1) end
    S.Set("arrowStyle", "simple")
    local amber, red = at(math.pi * 0.33), at(math.pi)
    assert(isBlue(at(0)) and isBlue(at(-0.1)) and amber[1] > 0.99 and amber[2] > 0.7 and red[1] > 0.99 and red[2] < 0.3, table.concat(amber, " ") .. " / " .. table.concat(red, " "))
    assert(math.abs(at(-1)[1] - at(1)[1]) < 1e-6, "left and right differ")
    S.Set("arrowColor", "colorPlain") for _, off in ipairs({ 0, 1, math.pi }) do assert(isBlue(at(off)), "not always blue") end
    S.Set("arrowColor", "colorDirection")
    -- in bronze it goes over to red without the amber that looks the same
    local isForeign = GF.Routes.IsForeign GF.Routes.IsForeign = function() return true end
    GF.Theme.UseGuide(true) accent = GF.Theme.bronze.accent
    local plain, half = at(0), at(math.pi * 0.5) assert(plain[1] > 0.99 and plain[2] < 0.75 and half[2] < 0.3 and at(math.pi)[2] < 0.3)
    S.Set("arrowColor", "colorPlain") assert(isBlue(at(1)), "not bronze") S.Set("arrowColor", "colorDirection")
    S.Set("arrowStyle", "crystal") A.Update() assert(A.frame.media == "arrow-crystal-bronze")
    GF.Routes.IsForeign = isForeign GF.Theme.UseGuide(false) A.Update() assert(A.frame.media == "arrow-crystal")
    A.frame.arrow.SetVertexColor = nil GetPlayerFacing = function() return 0 end A.Update()
end
MOCK_COMBAT = true S.Set("arrowCombat", true) assert(not A.frame:IsShown())
MOCK_COMBAT = false S.Set("arrowCombat", false) assert(A.frame:IsShown())
-- secret values: no arithmetic, no comparison, the usual speed instead
local SECRET = newproxy(true)
issecretvalue = function(v) return rawequal(v, SECRET) end
GetUnitSpeed = function() return SECRET end A.Update(true) assert(A.frame.way.text:find("|cff"))
local oldFacing, oldName = GetPlayerFacing, UnitName
GetPlayerFacing = function() return SECRET end A.Update(true) assert(not A.frame:IsShown()) O.DrawMinimap() W.canvas:UpdatePlayer()
local oldPosition = hbd.GetPlayerWorldPosition
hbd.GetPlayerWorldPosition = function() return SECRET, SECRET, SECRET end assert(T.PlayerPoint() == nil)
hbd.GetPlayerWorldPosition, GetPlayerFacing = oldPosition, oldFacing
GetUnitSpeed = function() return 0 end A.Update(true) T.Look() RunTimers()
-- dead: red, back to the corpse, whatever else is wanted; then the guide goes on
do
    local red, home, goal = GF.Theme.kinds.corpse, PLAYER_AT, T.Goal()
    local function look() clock = clock + 10 T.Look() RunTimers() T.Look() A.Update(true) O.DrawMinimap() end
    look() local died = T.PlayerPoint()
    MOCK_DEAD = "body" look()
    assert(T.corpse and T.Goal() == T.corpse and GF.Journey.Distance(T.corpse, died) == 0)
    assert(A.frame.showsSign and A.frame.way.text == GF.L.CORPSE_RELEASE, A.frame.way.text)
    MOCK_DEAD, PLAYER_AT = "ghost", { home[1] + 300, home[2] + 150, home[3] } look()
    assert(T.corpse.isReleased and GF.Journey.Distance(T.corpse, died) == 0)
    assert(not A.frame.showsSign and A.frame.media:find("%-red$") and A.frame.goal.text == GF.L.KIND_corpse, A.frame.media)
    assert(#T.legs == 1 and T.legs[1].isFromPlayer and #T.stops == 1, "ways of the guide are in the way")
    assert(GF.Theme.LegColor("walk", true, true) == red)
    do -- the lines on the minimap are really drawn in red
        local painter, seen, others = getmetatable(GF.RoutePainter.New(CreateFrame("Frame", nil, UIParent))).__index, 0, 0
        local stroke = painter.Stroke
        painter.Stroke = function(self, pool, x1, y1, x2, y2, width, color, ...)
            if color == red then seen = seen + 1 elseif color == GF.Theme.modes.walk then others = others + 1 end
            return stroke(self, pool, x1, y1, x2, y2, width, color, ...)
        end
        T.revision = T.revision + 1 O.DrawMinimap() painter.Stroke = stroke
        assert(seen > 0 and others == 0, seen .. " red, " .. others .. " blue")
    end
    local same = T.corpse look() assert(T.corpse == same)
    -- neither a pause nor a picked place nor the simple arrow change that
    GF.StepWindow.isSmall = true look() assert(A.frame:IsShown()) GF.StepWindow.isSmall = false
    T.SetTarget(goal) look() assert(T.Goal() == T.corpse and T.target == goal) T.SetTarget(nil)
    S.Set("arrowStyle", "simple") local color A.frame.arrow.SetVertexColor = function(_, ...) color = { ... } end look()
    assert(color[1] == red[1] and color[2] == red[2]) A.frame.arrow.SetVertexColor = nil S.Set("arrowStyle", "crystal")
    -- the game knows better where the corpse lies than the memory
    MOCK_DEAD = nil PLAYER_AT = home look() assert(not T.corpse and T.Goal() == goal and not A.frame.media:find("red"))
    local info = C_DeathInfo
    C_DeathInfo = { GetCorpseMapPosition = function(map) if map == goal.map then return CreateVector2D(goal.x, goal.y) end end }
    local best = C_Map.GetBestMapForUnit C_Map.GetBestMapForUnit = function() return goal.map end
    MOCK_DEAD = "ghost" look() assert(GF.Journey.Distance(T.corpse, goal) < 5, "not where the game says")
    PLAYER_AT = { goal.wx + 3, goal.wy, goal.instance } look() assert(A.frame.way.text == GF.L.CORPSE_REVIVE)
    C_DeathInfo, C_Map.GetBestMapForUnit = info, best
    MOCK_DEAD = "feigned" look() assert(not T.corpse, "only feigned")
    MOCK_DEAD = nil PLAYER_AT = home look()
end
-- own destination: leads there, ends on arrival
local spot2 = nodes[goal + 6]
GF.TargetMenu.LeadToNode(spot2) RunTimers()
-- the destination is told in a box of our own, which goes away by itself or with a click
do
    local T = GuideFusionToast local tick = T.scripts.OnUpdate
    assert(T:IsShown() and T.lines[1]:GetText() == GF.L.TARGET and T.lines[2]:GetText() == GF.Trip.target.title and T:GetHeight() > 40)
    tick(T, 3) assert(T:IsShown()) MOCK_OVER = true tick(T, 30) MOCK_OVER = false tick(T, 4.8) assert(T:IsShown() and T.isFading) tick(T, 1) assert(not T:IsShown())
    local N = GF.Notice N.Announce("pin", "A", "B", "C") assert(T:IsShown() and T.lines[3]:IsShown()) local high = T:GetHeight()
    N.Announce("compass", "A", "B", nil, true) assert(not T.lines[3]:IsShown() and T:GetHeight() < high)
    -- red for problems, blue for news, always above the windows, a way back closes it
    assert(T.tone == "problem" and T.looks.problem.border:IsShown() and not T.looks.news.border:IsShown())
    assert(T:GetFrameStrata() == "DIALOG" and (not W.frame or W.frame:GetFrameStrata() ~= "DIALOG"))
    local undone N.Tell("route", "A", "sentence", "back", function() undone = true end) assert(T.tone == "news" and T.button:IsShown())
    T.button:Click() assert(undone and not T:IsShown()) N.Fail("no") assert(T:IsShown() and T.tone == "problem" and not T.button:IsShown())
    N.Forget() assert(T:IsShown()) N.Tell("route", "A", "B", "back", function() end) N.Forget() assert(not T:IsShown()) N.Announce("pin", "A", "B")
    T.scripts.OnMouseDown(T) T:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", 50, 60) T.scripts.OnMouseUp(T) assert(T:IsShown(), "dragging closes it")
    T.scripts.OnMouseDown(T) T.scripts.OnMouseUp(T) assert(not T:IsShown())
end
assert(T.target and #T.stops == 1 and T.Goal() == T.target)
A.Update(true) W.canvas:UpdateFlag()
PLAYER_AT = { spot2.wx + 5, spot2.wy, spot2.instance } T.Look() RunTimers()
assert(not T.target and #T.stops > 1 and T.Goal().kind ~= "target")
W:SetView("zone") MOCK_X, MOCK_Y = W.canvas.frame:GetLeft() + W.canvas.width / 2, W.canvas.frame:GetTop() - W.canvas.height / 2
IsShiftKeyDown = function() return true end map.scripts.OnMouseUp(map, "LeftButton") IsShiftKeyDown = function() return false end
assert(T.target and math.abs(T.target.x - 0.5) < 0.01 and math.abs(T.target.y - 0.5) < 0.01)
T.SetTarget(nil)

-- step window
local SW = GF.StepWindow
RXPNS.arrowFrame, RXPNS.isHidden = CreateFrame("Frame", nil, UIParent), false
RXPNS.RXPFrame = CreateFrame("Frame", nil, UIParent)
local steps = RXPNS.currentGuide.steps
local current = steps[STEP]
current.active, current.index = true, STEP
RXPNS.RXPFrame.activeSteps = { current }
SW.Create()
assert(SW.frame:IsShown() and SW.frame.count.text == STEP .. " / " .. #steps, SW.frame.count.text)
local state = source.GetState(2)
assert(#state.steps == 1 and state.steps[1].isMain and #state.steps[1].lines > 0 and #state.following == 2,
    #state.steps .. " steps, " .. #state.following .. " following, hidden " .. tostring(current.hidewindow) .. tostring(current.hidetip) .. " index " .. tostring(current.index) .. " of " .. STEP)
for _, line in ipairs(state.steps[1].lines) do assert(not line.text:find("RXP_")) end
-- ticking goes through RestedXP's own function
RXPNS.UpdateMap = function() end
local ticked for _, line in ipairs(state.steps[1].lines) do if line.Toggle and not line.isDone then ticked = line break end end
if ticked then ticked.Toggle(true) local n = 0 for _, e in ipairs(current.elements) do if e.skip then n = n + 1 end end assert(n == 1 and RXPNS.updateSteps) end
SW.Read()
-- RestedXP's window is stowed, never hidden, even without the own one
local home = RXPNS.RXPFrame:GetParent()
assert(home ~= UIParent and RXPNS.RXPFrame:IsShown() and RXPNS.arrowFrame:GetParent() ~= UIParent)
-- RestedXP keeps quiet meanwhile, and gets the player's own settings back before it saves them
do
    local P = RXPNS.settings.profile
    P.soundOnFind, P.notifyOnTargetUpdates, P.enableFlyStepAnnouncements, P.enableDrowningWarningSound = 3175, true, true, true
    SW.TidyUp() SW.TidyUp()
    assert(P.soundOnFind == "none" and P.notifyOnTargetUpdates == false and P.enableFlyStepAnnouncements == false)
    assert(P.enableDrowningWarningSound == true and P.enableCompleteStepAnnouncements == false)
    P.soundOnFind = 8959 SW.TidyUp() assert(P.soundOnFind == "none", "a sound chosen meanwhile is heard")
    for _, frame in ipairs(ALL_FRAMES) do
        if frame.scripts.OnEvent then pcall(frame.scripts.OnEvent, frame, "PLAYER_LOGOUT") end
    end
    assert(P.soundOnFind == 8959 and P.notifyOnTargetUpdates == true and P.enableFlyStepAnnouncements == true)
    assert(P.enableCompleteStepAnnouncements == nil and P.enableCollectStepAnnouncements == nil)
    SW.TidyUp() assert(P.soundOnFind == "none")
end
S.Set("tracker", false) assert(RXPNS.RXPFrame:GetParent() ~= UIParent and not SW.frame:IsShown())
-- the same goes for its group window and its button at the world map, even if RestedXP uses the frame again
do
    local group, button, oldSecond, oldOrphans = CreateFrame("Frame", nil, UIParent), CreateFrame("Button", nil, UIParent), RXPNS.v2, RXPNS.orphans
    RXPNS.v2, RXPNS.orphans = { state = { activePartyStepFrame = { frame = group } } }, { button = button }
    S.Set("tracker", true) assert(group:GetParent() ~= UIParent and button:GetParent() ~= UIParent and group:IsShown())
    RXPNS.v2.state.activePartyStepFrame = nil group:SetParent(UIParent) SW.TidyUp() assert(group:GetParent() == UIParent)
    RXPNS.v2.state.activePartyStepFrame = { frame = group } SW.TidyUp() assert(group:GetParent() ~= UIParent, "comes back with the next group")
    S.Set("tracker", false) assert(group:GetParent() ~= UIParent and button:GetParent() ~= UIParent)
    RXPNS.v2, RXPNS.orphans = oldSecond, oldOrphans
end
S.Set("arrow", false) assert(RXPNS.arrowFrame:GetParent() ~= UIParent)
S.Set("arrow", true) S.Set("tracker", true) assert(SW.frame:IsShown())
-- back and next
local asked RXPNS.SetStep = function(n) asked = n end
source.GoToStep(1) assert(asked == STEP + 1)
asked = nil source.GoToStep(-1) assert(asked == nil or asked < STEP)
-- asleep, and no guide at all
RXPNS.isHidden = true SW.Read() assert(source.GetState(0).problem) RXPNS.isHidden = false
local guide = RXPNS.currentGuide RXPNS.currentGuide = nil SW.Read()
assert(SW.frame:IsShown() and SW.rows[1].text.text == GF.L.NO_ACTIVE) RXPNS.currentGuide = guide

-- three views: everything, the next steps, only the task
hooksecurefunc = function(t, name, f) if type(t) == "string" then t, name, f = _G, t, name end local old = t[name] t[name] = function(...) local r = old(...) f(...) return r end end
S.Set("trackerView", "full")
local list = SW.list
local function shownRows(rows) local n = 0 for _, r in ipairs(rows) do if r.shown then n = n + 1 end end return n end
assert(list.frame:IsShown() and #list.indices > 50 and shownRows(list.rows) > 2 and shownRows(list.rows) < 40)
for _, r in ipairs(list.rows) do assert(not r.shown or r.step > STEP and not r.isActive, "a step stands in the window twice") end
assert(list.caption.text.text == GF.L.COMING_UP)
local fullHeight = SW.frame:GetHeight()
list.frame.scripts.OnMouseWheel(list.frame, -1) list.frame.scripts.OnMouseWheel(list.frame, -1)
local scrolled = list.first SW.Read() assert(not list.isFollowing and list.first == scrolled)
assert(list.caption.text.text == GF.L.NOW) list.caption:Click() assert(list.isFollowing and list.first ~= scrolled)
list:ScrollTo(9999) assert(list.rows[list.used].step == list.indices[#list.indices], "the end is missing")
list:ScrollTo(-5) assert(list.first == 1)
list.rows[2]:Click() assert(list.menu.rows[2].text == GF.L.STEP_GO)
asked = nil list.menu.buttons[2]:Click() assert(asked == list.rows[2].step and list.isFollowing)
S.Set("trackerView", "compact") assert(not list.frame:IsShown() and SW.frame:GetHeight() < fullHeight and SW.frame.name:IsShown())
local compactHeight = SW.frame:GetHeight()
S.Set("trackerView", "ultra")
assert(SW.frame:GetHeight() < compactHeight and not SW.frame.name:IsShown() and shownRows(SW.rows) <= 2 and SW.frame.meta:GetText():find(STEP .. " / ", 1, true) and not SW.frame.view:IsShown())
-- its menu stands on top at the right, also with a single guide
do
    local GT, menu = GF.GuideTabs, GF.GuideTabs.menu
    assert(menu:IsShown() and not GT.frame:IsShown() and GT.side == "TOP" and GT.Above() > 0)
    assert(menu.points[1][1] == "BOTTOMRIGHT" and menu.points[1][3] == "TOPRIGHT" and menu.shell.points[1][1] == "TOPRIGHT")
    local show, asked = SW.ShowMenu, false SW.ShowMenu = function() asked = true end menu.button:Click() assert(asked) SW.ShowMenu = show
end
-- the smallest view: sign, text and box at one height
do
    local rowsEnd = 0
    for _, r in ipairs(SW.rows) do if r.shown then
        local icon, box = r.icon.points[1], r.box.points[1]
        assert(icon[1] == "CENTER" and box[1] == "CENTER" and icon[5] == box[5], "sign and box at different heights")
        assert(math.abs(r.text.points[1][5] - icon[5] - SW.frame.ruler:GetStringHeight() / 2) < 1, "text beside the middle")
        rowsEnd = math.max(rowsEnd, -r.points[1][5] + r:GetHeight())
    end end
    assert(-SW.frame.meta.points[1][5] > rowsEnd)
end
-- paused: the title is left, arrow and maps are empty, also those of RestedXP
do
    local F, A = SW.frame, GF.Arrow
    for _, view in ipairs({ "full", "compact", "ultra" }) do
        S.Set("trackerView", view) local height = F:GetHeight() RunTimers() O.DrawMinimap() local lines = drawn(Minimap) assert(lines > 0) A.Update(true) assert(A.frame:IsShown())
        SW.SetSmall(true) A.Update(true)
        assert(F:IsShown() and F:GetHeight() < 40 and not A.frame:IsShown() and F.name:IsShown() and F.small:IsShown() and F.small.icon:IsShown(), view)
        for _, part in ipairs({ F.body, F.back, F.place, F.bar, F.share, F.meta, F.headRule, F.footRule, list.frame, GF.GuideTabs.frame }) do assert(not part:IsShown(), view) end
        assert(shownRows(SW.bars) == 0)
        -- pause, menu, window: from left to right, also while paused
        assert(F.view:IsShown() and F.open:IsShown() and F.open.points[1][1] == "TOPRIGHT" and F.view.points[1][2] == F.open and F.small.points[1][2] == F.view and not GF.GuideTabs.menu:IsShown())
        O.DrawMinimap() assert(drawn(Minimap) == 0, "the minimap still shows the way")
        F.pick:Click() A.Update(true) O.DrawMinimap() assert(drawn(Minimap) == lines, "the way does not come back")
        assert(not SW.isSmall and F:GetHeight() == height and A.frame:IsShown() and F.body:IsShown() and F.small:IsShown() == (view ~= "ultra"), view)
    end
    -- a dungeon pauses it by itself; opened there it stays open until the next one
    MOCK_INSIDE = "party" SW.Read() assert(SW.isSmall) F.small:Click() assert(not SW.isSmall) SW.Read() assert(not SW.isSmall)
    MOCK_INSIDE = nil SW.Read() assert(not SW.isSmall) MOCK_INSIDE = "raid" SW.Read() assert(SW.isSmall)
    MOCK_INSIDE = "pvp" SW.Read() assert(not SW.isSmall) MOCK_INSIDE = "party" S.Set("trackerDungeon", false) assert(not SW.isSmall) S.Set("trackerDungeon", true) assert(SW.isSmall)
    -- without the window nothing brings the arrow back, so it stays
    S.Set("tracker", false) A.Update(true) assert(A.frame:IsShown()) S.Set("tracker", true) assert(SW.isSmall)
    MOCK_INSIDE = nil SW.SetSmall(true) MOCK_INSIDE = "party" SW.Read() SW.SetSmall(false) assert(not SW.isSmall) MOCK_INSIDE = nil SW.Read() assert(SW.isSmall, "not as it was before") SW.SetSmall(false)
    S.Set("trackerView", "ultra")
end
SW.frame.scripts.OnMouseUp(SW.frame, "RightButton")
-- menus: lines between the groups, others open beside a row when the mouse rests on it
do
    local M = SW.menu
    local function row(menu, text) for _, b in ipairs(menu.buttons) do if b.shown and b.item.text == text then return b end end error("no row " .. text) end
    local function hover(menu, text) if menu.hovered then local old = menu.hovered old.scripts.OnLeave(old) end local b = row(menu, text) b.scripts.OnEnter(b) return b end
    local rules = 0 for _, b in ipairs(M.buttons) do if b.shown and b.item.isRule then rules = rules + 1 assert(b.rule:IsShown() and b:GetHeight() < 24) end end
    assert(rules == 2 and row(M, GF.L.VIEW).arrow:IsShown() and not row(M, GF.L.STEP_NEXT).arrow:IsShown())
    hover(M, GF.L.VIEW) hover(M, GF.L.STEP_NEXT) RunTimers() assert(not M.openButton, "opens although the mouse only passed by")
    local views = hover(M, GF.L.VIEW) assert(not M.openButton) RunTimers()
    assert(M.openButton == views and M.child.frame:IsShown() and #M.child.rows == 3)
    views.scripts.OnLeave(views) M.hovered = nil RunTimers() assert(M.child.frame:IsShown(), "closed on the way into it")
    -- three deep: guides, series, chapters
    hover(M, GF.L.SWITCH_GUIDE) RunTimers() local guides = M.child assert(#guides.rows > 5 and guides.frame:IsShown())
    local series for _, r in ipairs(guides.rows) do if r.submenu then series = r end end
    guides:ScrollTo(99) hover(guides, series.text) RunTimers() assert(guides.child.frame:IsShown() and guides.child.rows[1].badge)
    hover(M, GF.L.OPEN_WINDOW) RunTimers() assert(not guides.frame:IsShown() and not guides.child.frame:IsShown() and not M.openButton)
    local ranges = 0 for i, item in ipairs(guides.items) do if item.isRule then ranges = ranges + 1 assert(i > 1 and not guides.items[i - 1].isRule and i < #guides.items) end end assert(ranges >= 2)
    -- a click does the same, and one on a row closes all of them
    row(M, GF.L.VIEW):Click() row(M.child, GF.L.CHOICE_full):Click()
    assert(not M.shade:IsShown() and S.Get("trackerView") == "full")
    M:Show({ { text = "a", onClick = function() end } }) assert(not M.child.frame:IsShown(), "the old one comes back") M:Hide()
end
-- grows upwards: the lower edge stands still; a limited height is kept, the rest can be scrolled
do
    local F, before = SW.frame, current.elements
    local function long(count) local list = {} for i = 1, count do list[i] = { text = "Task number " .. i, tag = "collect" } end current.elements = list SW.signature = nil SW.Read() end
    assert(S.Get("trackerGrow") == "growUp" and S.Get("trackerLimit") and F.growsUp, "the defaults") S.Set("trackerGrow", "growDown") S.Set("trackerLimit", false)
    S.Set("trackerView", "compact") F:ClearAllPoints() F:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", 200, 600)
    long(2) local height, bottom = F:GetHeight(), F:GetBottom()
    S.Set("trackerGrow", "growUp") long(12) assert(F:GetHeight() > height + 100 and F:GetBottom() == bottom and F:GetTop() > 600)
    assert(GuideFusionDB.floating.tracker[1] == "BOTTOMLEFT") assert(SW.range == 0 and not F.body.wheel and not SW.scrollBar.frame:IsShown())
    local top = F:GetTop() S.Set("trackerGrow", "growDown") long(2) assert(F:GetTop() == top)
    -- a place from before this setting: the window stays where it is while a guide is shown
    do
        local place, frame, rows, bars, shown = GuideFusionDB.floating.tracker, SW.frame, SW.rows, SW.bars, RXPNS.currentGuide
        assert(place[1] == "TOPLEFT") S.Set("trackerGrow", "growUp") GuideFusionDB.floating.tracker = { "TOPLEFT", "BOTTOMLEFT", 200, 600 }
        local oldList, oldBar = SW.list, SW.scrollBar
        RXPNS.currentGuide = nil SW.Create() assert(not SW.frame.growsUp and SW.frame:GetTop() == 600)
        RXPNS.currentGuide = shown long(8) assert(SW.frame.growsUp and math.abs(SW.frame:GetTop() - 600) < 0.01, SW.frame:GetTop())
        local low = SW.frame:GetBottom() long(2) assert(math.abs(SW.frame:GetBottom() - low) < 0.01)
        SW.frame:Hide() SW.frame, SW.rows, SW.bars, SW.list, SW.scrollBar, GuideFusionSteps = frame, rows, bars, oldList, oldBar, frame
        F:ClearAllPoints() F:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", 200, 600) F.growsUp = false S.Set("trackerGrow", "growDown")
    end
    S.Set("trackerLimit", true) S.Set("trackerMax", 260) long(2) assert(F:GetHeight() < 260 and SW.range == 0)
    for _, view in ipairs({ "compact", "full" }) do
        S.Set("trackerView", view) long(40) assert(math.abs(F:GetHeight() - 260) < 1, view .. F:GetHeight()) assert(SW.range > 300 and F.body.wheel and SW.scrollBar.frame:IsShown())
    end
    assert(list.height == 80 and SW.scroll == 0 and SW.rows[1].mouse and not SW.rows[39].mouse)
    F.body.scripts.OnMouseWheel(F.body, -1) assert(SW.scroll == 30) long(40) assert(SW.scroll == 30, "a tick must not lose the place")
    SW.ScrollTo(9999) assert(SW.scroll == SW.range and not SW.rows[1].mouse and SW.rows[40].mouse)
    current.elements = before SW.signature = nil SW.Read() assert(SW.scroll <= SW.range)
    S.Set("trackerMax", 900) assert(list.height == S.Get("trackerList"))
    S.Set("trackerView", "ultra") assert(SW.range == 0) S.Set("trackerMax", 500) S.Set("trackerGrow", "growUp") S.Set("trackerView", "full")
end
-- a step without a text of its own says what to do, in every view
do
    local QD = GF.QuestData
    local quest, place = nil, nil
    for _, id in ipairs(QD.AllIds()) do if not quest and #(QD.Get("Quest", id, "objectivesText") or {}) > 0 and #QD.Objectives(id) == 2 then quest = id end end
    local before, i = current.elements, STEP
    for _, e in ipairs(before) do if e.zone and e.arrow and not e.lowPrio then place = place or e end end
    if not place then for _, s in ipairs(steps) do for _, e in ipairs(s.elements) do if not place and e.tag == "goto" and e.arrow and e.zone and e.x then place = e end end end end
    local function ultra() S.Set("trackerView", "ultra") SW.signature = nil SW.Read() local shown = {} for _, r in ipairs(SW.rows) do if r.shown then shown[#shown + 1] = r.text.text end end S.Set("trackerView", "full") return table.concat(shown, "\n") end
    current.elements = { place, { tag = "complete", questId = quest, obj = 1, text = " " }, { tag = "complete", questId = quest, obj = 2, text = " " } }
    local lines = source.GetState(0).steps[1].lines
    assert(#lines == 2 and lines[1].text:find(QD.Name(quest), 1, true) and lines[1].text ~= lines[2].text and lines[1].sign.kind == "complete" and lines[1].Toggle)
    -- while RestedXP still waits for the game
    current.elements[2].text, current.elements[2].requestFromServer = "Retrieving quest data...", true assert(source.GetState(0).steps[1].lines[1].text == lines[1].text)
    print("  step without text: " .. lines[1].text .. " / " .. lines[2].text)
    assert(ultra():find(QD.Name(quest), 1, true) and source.GetStepText(i):find(QD.Name(quest), 1, true))
    -- our own order and its objectives are one task: a line for each, not both
    local orders = QD.Orders(quest)
    current.elements = { place, { text = QD.Task(quest), textOnly = true, isOrder = true }, { tag = "complete", questId = quest, obj = 1, text = " " }, { tag = "complete", questId = quest, obj = 2, text = " " } }
    lines = source.GetState(0).steps[1].lines
    assert(#lines == 2 and lines[1].text == orders[1].text and lines[2].text == orders[2].text and lines[1].Toggle and lines[1].quest == QD.Name(quest))
    assert(source.GetStepLines(i)[1].text == orders[1].text and #source.GetStepLines(i) == 2)
    SW.signature = nil SW.Read() assert(SW.frame.placeNote:GetText():find(QD.Name(quest), 1, true), "the quest is not named")
    -- the count stays, also if the game lists the objectives in another order
    current.elements[3].text, current.elements[4].text = orders[2].name .. " slain: 3/8", orders[1].name .. " slain: 0/5"
    lines = source.GetState(0).steps[1].lines assert(#lines == 2 and lines[1].text == orders[2].text .. "  3/8" and lines[2].text == orders[1].text .. "  0/5")
    -- after a reload RestedXP has no count yet: it comes from the quest log
    do
        local oldLog, oldOn = C_QuestLog, RXPNS.IsOnQuest
        local log = { { text = orders[2].name .. " slain: 1/8", numFulfilled = 1, numRequired = 8 }, { text = orders[1].name, numFulfilled = 0, numRequired = 5 } }
        C_QuestLog = setmetatable({ GetQuestObjectives = function(id) return id == quest and log or nil end }, { __index = oldLog })
        for _, stale in ipairs({ " ", orders[1].name }) do
            current.elements[3].text, current.elements[4].text = stale, stale
            RXPNS.IsOnQuest = function() return true end
            lines = source.GetState(0).steps[1].lines assert(#lines == 2 and lines[1].text == orders[2].text .. "  1/8" and lines[2].text == orders[1].text .. "  0/5", lines[1].text)
        end
        log[1].numFulfilled, log[1].text = 2, orders[2].name .. " slain: 2/8" assert(source.GetState(0).steps[1].lines[1].text:find("2/8"))
        RXPNS.IsOnQuest = function() return false end assert(not source.GetState(0).steps[1].lines[1].text:find("%d/%d"))
        -- one objective whose item has no name yet
        local single for _, id in ipairs(QD.AllIds()) do if not single and #QD.Objectives(id) == 1 and QD.Orders(id)[1].text then single = id end end
        quest, log = single, { { text = " : 0/1", numFulfilled = 0, numRequired = 1 } } RXPNS.IsOnQuest = function() return true end
        local kept = current.elements current.elements = { place, { text = "x", textOnly = true, isOrder = true }, { tag = "complete", questId = single, obj = 1, text = " " } }
        lines = source.GetState(0).steps[1].lines assert(#lines == 1 and lines[1].text == QD.Orders(single)[1].text .. "  0/1", lines[1].text)
        current.elements = kept C_QuestLog, RXPNS.IsOnQuest = oldLog, oldOn
    end
    -- a text that fits no objective: everything is shown as it is
    current.elements[4].text = orders[1].name
    current.elements[3].text = "Something else: 1/2" lines = source.GetState(0).steps[1].lines assert(#lines == 3 and lines[2].text == "Something else: 1/2")
    current.elements = { place } assert(ultra():find("marked place") and source.GetStepText(i):find("marked place"))
    current.elements = {} assert(ultra():find(GF.L.STEP_SILENT, 1, true))
    current.elements = before SW.signature = nil SW.Read()
end
-- what runs alongside stands in a box of its own above the step
do
    local F, real = SW.frame, source.GetState
    local function lines(name, count) local all = {} for i = 1, count do all[i] = { text = name .. i, isDone = false, Toggle = function() end } end return all end
    local many = 2
    source.GetState = function(ahead) local s = real(ahead) s.steps = { { index = s.step, isMain = true, lines = lines("Main ", 2) }, { index = 1, isMain = false, lines = lines("Side ", many) } } return s end
    local function row(text) for _, r in ipairs(SW.rows) do if r:IsShown() and r.text.text == text then return r end end end
    local side = F.side GuideFusionDB.sideClosed = { compact = false }
    for _, view in ipairs({ "full", "compact" }) do
        S.Set("trackerView", view) many = 0 SW.signature = nil SW.Read() local height = F:GetHeight() assert(not side.frame:IsShown() and side:Above() == 0)
        many = 2 SW.signature = nil SW.Read() local a, b = row("Side 1"), row("Main 1")
        assert(side.frame:IsShown() and a:GetParent() == side.frame and b:GetParent() == F.content and a.mouse and b.mouse and F:GetHeight() == height, view)
        -- the limit is one for the steps: the other window shows everything
        S.Set("trackerLimit", true) S.Set("trackerMax", 260) many = 12 SW.signature = nil SW.Read()
        assert(F:GetHeight() <= 260.5 and row("Side 12").mouse and side.frame:GetHeight() > 12 * 15 and row("Main 1").mouse, view)
        S.Set("trackerMax", 500)
    end
    -- text of another size, in the window, the box and the list
    do
        S.Set("trackerView", "full") S.Set("trackerLimit", false) many = 2 SW.signature = nil SW.Read()
        local sizes = {} local function size(text) return sizes[text] end
        local texts = { row("Main 1").text, row("Side 1").text, F.placeName, side.frame.heading, SW.list.rows[1].number, SW.list.rows[1].parts[1].text } local before = {}
        for _, text in ipairs({ F.name, unpack(texts) }) do text.SetFont = function(t, _, height) sizes[t] = height end end
        S.Set("trackerText", 105) S.Set("trackerText", 100) SW.Read() for i, text in ipairs(texts) do before[i] = size(text) assert(before[i] >= 11, i) end
        S.Set("trackerText", 150) SW.Read() for i, text in ipairs(texts) do assert(math.abs(size(text) - before[i] * 1.5) < 0.01, i) end assert(size(F.name) == nil)
        S.Set("trackerText", 80) SW.Read() assert(math.abs(size(texts[1]) - before[1] * 0.8) < 0.01)
        S.Set("trackerText", 100) S.Set("trackerLimit", true) SW.Read() for i, text in ipairs(texts) do assert(size(text) == before[i]) end
        for _, text in ipairs({ F.name, unpack(texts) }) do text.SetFont = nil end
    end
    -- the smaller the view, the less of it: everything, the open tasks, only their number
    do
        local said, open, done = { text = "Slay them", isDone = false }, { text = "Claws: 1/8", isDone = false, Toggle = function() end }, { text = "Teeth 8/8", isDone = true, Toggle = function() end }
        local usual = source.GetState
        source.GetState = function(ahead) local s = real(ahead) s.steps = { { index = s.step, isMain = true, lines = { { text = "Travel there", isDone = false } } }, { index = 1, isMain = false, lines = { said, open, done } } } return s end
        local function shown() local all = {} for _, r in ipairs(SW.rows) do if r:IsShown() and r.isSide then all[#all + 1] = r.text.text .. "=" .. r.count.text end end return table.concat(all, "|") end
        local function about(r) return GF.Theme.WithoutColors(table.concat(r.about, "|")) end
        S.Set("trackerView", "full") SW.Read() assert(shown() == "Claws=1/8", shown())
        S.Set("trackerView", "compact") SW.Read() assert(shown() == "Claws=1/8", shown())
        for _, r in ipairs(SW.rows) do if r:IsShown() and r.isSide then assert(about(r) == GF.L.ALONGSIDE .. "|Slay them|Claws: 1/8|Teeth 8/8", about(r)) end end
        S.Set("trackerView", "ultra") SW.Read() assert(shown() == "" and row("Travel there") and F.meta.text:find(GF.L.MORE_OPEN:format(1), 1, true), F.meta.text)
        assert(about(row("Travel there")):find("|Travel there|" .. GF.L.ALONGSIDE .. "|Slay them", 1, true), about(row("Travel there")))
        -- a click on the heading leaves only that, also after a reload, and another brings the tasks back
        S.Set("trackerView", "full") SW.Read() local head, high = side.frame.head, side.frame:GetHeight() head:Click()
        assert(GuideFusionDB.sideClosed.full and side.frame:IsShown() and shown() == "" and side.frame:GetHeight() < high and head.count.text == GF.L.ALONGSIDE_OPEN:format(1))
        head.scripts.OnEnter(head) assert(side.tasks[1] == "Claws: 1/8" and GF.Tip:IsShown()) head.scripts.OnLeave(head)
        head:Click() assert(not GuideFusionDB.sideClosed.full and shown() == "Claws=1/8" and side.frame:GetHeight() == high)
        -- the compact view begins closed, and each view keeps its own
        GuideFusionDB.sideClosed = nil SW.signature = nil SW.Read() assert(shown() == "Claws=1/8") S.Set("trackerView", "compact") SW.Read() assert(shown() == "" and side.frame:IsShown())
        head:Click() assert(shown() == "Claws=1/8") S.Set("trackerView", "full") SW.Read() head:Click() assert(shown() == "") S.Set("trackerView", "compact") SW.Read() assert(shown() == "Claws=1/8")
        S.Set("trackerView", "full") SW.Read() head:Click() assert(shown() == "Claws=1/8")
        -- the count can stand first, and a step without tasks still says what to do
        open.text = "1/8 Claws" SW.signature = nil SW.Read() assert(shown() == "Claws=1/8", shown()) open.text = "Free the bear" SW.signature = nil SW.Read() assert(shown() == "Free the bear=", shown())
        local toggles = { open.Toggle, done.Toggle } open.Toggle, done.Toggle = nil, nil SW.signature = nil SW.Read()
        assert(row("Slay them") and row("Free the bear") and not row("Teeth 8/8")) open.Toggle, done.Toggle = unpack(toggles)
        open.isDone = true S.Set("trackerView", "compact") SW.signature = nil SW.Read() assert(not side.frame:IsShown())
        source.GetState = usual S.Set("trackerView", "full") SW.signature = nil SW.Read()
    end
    -- the current step: tasks first, then the enemies, then advice; the compact view keeps that for the tooltip
    do
        local usual = source.GetState
        local order, advice = { text = "Kill Rex", foes = "Rex, Old Rex", isDone = false }, { text = "They sleep at night", isHint = true, isDone = false }
        local bones, scales = { text = "Bones: 6/8", isDone = false, Toggle = function() end }, { text = "Scales: 8/8", isDone = true, Toggle = function() end }
        local own = { { text = "Go there", isDone = false }, order, advice, bones, scales }
        source.GetState = function(ahead) local s = real(ahead) s.steps = { { index = s.step, isMain = true, lines = own } } return s end
        local function shown() local all = {} for _, r in ipairs(SW.rows) do if r:IsShown() and not r.isSide and r.line ~= nil or r:IsShown() and r.text.text == "Rex, Old Rex" then all[#all + 1] = r.text.text .. (r.count:IsShown() and "=" .. r.count.text or "") end end return table.concat(all, "|") end
        S.Set("trackerView", "full") SW.signature = nil SW.Read() assert(shown() == "Go there|Bones=6/8|Scales=8/8|Rex, Old Rex|They sleep at night", shown())
        assert(table.concat(row("Bones").about, "|"):find("Kill Rex", 1, true))
        S.Set("trackerView", "compact") SW.Read() assert(shown():find("^Go there|Bones  |T[^|]+|t=6/8|Scales=8/8|Rex, Old Rex$"), shown())
        bones.isDone = true SW.signature = nil SW.Read() assert(shown():find("They sleep at night", 1, true), "advice is lost without a task") bones.isDone = false
        S.Set("trackerView", "ultra") SW.Read() assert(row("Go there") and not row("Kill Rex"))
        -- advice right below a task stays there
        own = { bones, advice, scales } S.Set("trackerView", "full") SW.signature = nil SW.Read() assert(shown() == "Bones=6/8|They sleep at night|Scales=8/8", shown())
        source.GetState = usual SW.signature = nil SW.Read()
    end
    -- above the window, below it at the upper end of the screen
    local points = { F:GetPoint() } many = 2
    F:ClearAllPoints() F:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", 300, 200) SW.signature = nil SW.Read() assert(side.side == "TOP" and side:Above() > 40)
    F:ClearAllPoints() F:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", 300, UIParent:GetHeight()) SW.Read() assert(side.side == "BOTTOM" and side:Above() == 0, side.side)
    F:ClearAllPoints() F:SetPoint(unpack(points, 1, 5))
    S.Set("trackerView", "ultra") SW.Read() assert(not F.side.frame:IsShown()) S.Set("trackerView", "full")
    many = 0 SW.signature = nil SW.Read() assert(not F.side.frame:IsShown() and row("Main 1").top < 200)
    source.GetState = real S.Set("trackerMax", 500) SW.signature = nil SW.Read()
end
-- running times
RXPNS.StartTimer = function() end
source.GetTimers() RXPNS.StartTimer(133, "Crossroads") RXPNS.StartTimer(5, "Wait") RXPNS.StartTimer(0, "nothing")
SW.Read() assert(shownRows(SW.bars) == 2 and SW.bars[1].text.text == "Wait" and SW.bars[2].rest.text == "2:13")
clock = clock + 70 SW.Read() assert(shownRows(SW.bars) == 1 and SW.bars[1].rest.text == "1:03" and SW.bars[1].fill.w > 100)
S.Set("trackerTimers", false) assert(shownRows(SW.bars) == 0) S.Set("trackerTimers", true)
clock = clock + 70 SW.Read() assert(shownRows(SW.bars) == 0)
-- a flight nobody suggested has a timer as well, but never two
do
    local from, to = 23, 25 -- Orgrimmar, Crossroads
    local nodes = { { slotIndex = 1, nodeID = from, name = "Here", state = 0 }, { slotIndex = 2, nodeID = to, name = "There", state = 1 } }
    local oldMap, oldState, take, open = C_TaxiMap, Enum.FlightPathState, nil, nil
    C_TaxiMap = { GetAllTaxiNodes = function() return nodes end } Enum.FlightPathState = { Current = 0 }
    TakeTaxiNode = function() end local create = CreateFrame
    CreateFrame = function(...) local f = create(...) local set = f.SetScript f.SetScript = function(s, n, h) if n == "OnEvent" then open = h end return set(s, n, h) end return f end
    GF.Flights.Create() CreateFrame = create GetNumRoutes = function() return 1 end TaxiGetNodeSlot = function() return 2 end
    open(nil, "TAXIMAP_OPENED") TakeTaxiNode(2) assert(GF.Flights.Current(), "no course") SW.Read() assert(shownRows(SW.bars) == 1, "not there at once")
    MOCK_TAXI = true SW.Read() assert(shownRows(SW.bars) == 1 and SW.bars[1].text.text == "There" and SW.bars[1].rest.text ~= "0:00", "no timer")
    do -- RestedXP takes the flight for another one: only the chosen one is shown, other timers stay
        local info, names = RXPNS.flightInfo, RXPCData.flightPaths
        RXPNS.flightInfo, RXPCData.flightPaths = { dest = 80, startFlight = clock }, { [80] = "Ratchet" }
        RXPNS.StartTimer(309, "Ratchet") RXPNS.StartTimer(40, "Wait") SW.signature = nil SW.Read()
        assert(shownRows(SW.bars) == 2 and SW.bars[1].text.text == "There" and SW.bars[2].text.text == "Wait", "a flight to somewhere else")
        local list = source.GetTimers() for _, t in ipairs(list) do t.till = 0 end source.GetTimers()
        RXPNS.flightInfo, RXPCData.flightPaths = info, names SW.signature = nil SW.Read()
    end
    print("  flight without suggestion: " .. SW.bars[1].rest.text)
    RXPNS.StartTimer(100, "There") SW.Read() assert(shownRows(SW.bars) == 1, "two timers for one flight")
    MOCK_TAXI = false clock = clock + 200 SW.Read() assert(shownRows(SW.bars) == 0 and not GF.Flights.Current())
    C_TaxiMap, Enum.FlightPathState, TakeTaxiNode, GetNumRoutes, TaxiGetNodeSlot = oldMap, oldState, nil, nil, nil
end
-- buttons mirror RestedXP's
local AB = GF.ActionBar
local function window(...) local f = CreateFrame("Frame", nil, UIParent) f.isProtected = true return { frame = f, buttonList = { ... } } end
local function theirs(fields) local b = CreateFrame("Button") for k, v in pairs(fields) do b[k] = v end return b end
local item = theirs({ itemId = 4854, name = "Potion", bag = 0, slot = 1 }) item.icon = item:CreateTexture() item.icon.file = 134400
item:SetAttribute("type1", "item") item:SetAttribute("item", "item:4854")
local foe = theirs({ targetData = { name = "Zalazane", kind = "mob" } }) foe:SetAttribute("type", "macro") foe:SetAttribute("macrotext", "/targetexact Zalazane")
RXPNS.IsSecretValue = function() return false end RXPNS.GetItemCooldown = function() return 1, 30 end
RXPNS.activeItemWindow = window(item)
RXPNS.targeting = { activeTargetWindow = window() }
RXPNS.targeting.activeTargetWindow.friendlyTargetButtons, RXPNS.targeting.activeTargetWindow.enemyTargetButtons = {}, { foe }
AB.Create()
local U, G = AB.use, AB.target assert(shownRows(U.buttons) == 1 and shownRows(G.buttons) == 1 and U.buttons[1]:GetAttribute("item") == "item:4854" and U.buttons[1].icon.file == 134400)
assert(G.buttons[1]:GetAttribute("macrotext") == "/targetexact Zalazane" and G.buttons[1]:GetAttribute("item") == nil and U.buttons[1].duration == 30)
do -- two bars with a place each: items below the arrow, targets on the step window, and they move on their own
    assert(U.frame.placeKey ~= G.frame.placeKey and U.frame.points[1][1] == "TOP" and G.frame.points[1][1] == "BOTTOMLEFT")
    U.frame.isMoving = true GF.Floating.Drop(U.frame) assert(GF.Floating.HasPlace(U.frame) and not GF.Floating.HasPlace(G.frame)) GF.Floating.Reset(U.frame) AB.Read()
    assert(not GF.Floating.HasPlace(U.frame) and U.frame.points[1][1] == "TOP")
    local near = AB.IsNear AB.IsNear = function() return true end AB.Read() assert(U.buttons[1].glow:IsShown(), "no light at the goal")
    AB.IsNear = function() return false end AB.Read() assert(not U.buttons[1].glow:IsShown()) AB.IsNear = near
    S.Set("useButtons", false) AB.Read() assert(not U.frame:IsShown() and G.frame:IsShown()) S.Set("useButtons", true) AB.Read()
end
-- while the player waits for others, the way leads back to their step
do
    local real, goal = GF.Wait.Step, assert(T.Goal()) local _, at = source.GetActive()
    local other for step = 1, 200 do if step < at - 1 or step > at + 1 then other = step break end end
    GF.Wait.Step = function() return other end T.Refresh() RunTimers() assert(T.Goal() ~= goal and T.Goal().step >= other, "does not lead back")
    GF.Wait.Step = real T.Refresh() RunTimers() assert(T.Goal() == goal, "stays at the old step")
end
-- the game only finds an enemy by the name it uses itself
do
    local real, macro = GF.Names.Local, foe:GetAttribute("macrotext")
    GF.Names.Local = function(name) return name == "Zalazane" and "Salasane" or nil end foe:SetAttribute("macrotext", "/cleartarget\n/targetexact Zalazane\n/tm 8")
    AB.Read() assert(G.buttons[1]:GetAttribute("macrotext") == "/cleartarget\n/targetexact Salasane\n/tm 8" and G.buttons[1].action.name == "Salasane")
    GF.Names.Local = real foe:SetAttribute("macrotext", macro) AB.Read()
end
UnitName = function() return "Zalazane" end AB.events.scripts.OnEvent(AB.events, "PLAYER_TARGET_CHANGED") assert(G.buttons[1].icon.file == "portrait:target")
SW.TidyUp() assert(RXPNS.activeItemWindow.frame:GetParent() ~= UIParent) AB.Read() assert(shownRows(U.buttons) + shownRows(G.buttons) == 2)
S.Set("buttons", false) assert(RXPNS.activeItemWindow.frame:GetParent() ~= UIParent) S.Set("useButtons", false) assert(RXPNS.activeItemWindow.frame:GetParent() == UIParent) S.Set("buttons", true) S.Set("useButtons", true)
-- in combat nothing locked is touched, afterwards it catches up
MOCK_COMBAT = true item:Hide() AB.Read() assert(shownRows(U.buttons) == 1 and shownRows(G.buttons) == 1)
S.Set("useButtons", false) S.Set("buttons", false) assert(RXPNS.activeItemWindow.frame:GetParent() ~= UIParent) S.Set("buttons", true) S.Set("useButtons", true)
MOCK_COMBAT = false AB.Read() assert(shownRows(U.buttons) == 0 and not U.frame:IsShown() and shownRows(G.buttons) == 1)
S.Set("buttons", false) AB.Read() assert(not G.frame:IsShown()) S.Set("buttons", true)

-- far away: to the flight master, with the flight, and on by foot
local crossroads, taurajo
for _, p in ipairs(source.GetFlights()) do if p.flight == 25 then crossroads = p elseif p.flight == 77 then taurajo = p end end
RXPCData.flightPaths = { [25] = "Crossroads", [77] = "Camp Taurajo" }
local function look(wx, wy, instance, seconds) PLAYER_AT = { wx, wy, instance } clock = clock + (seconds or 10) T.Look() RunTimers() end
look(crossroads.wx + 150, crossroads.wy + 80, 1)
T.SetTarget(GF.Geo.NewTarget(1413, 0.45, 0.62, "far")) RunTimers()
assert(#T.legs == 3 and T.legs[2].mode == "fly" and #T.stops == 2 and T.stops[1].isCurrent and T.Waypoint().title:find("Camp Taurajo"))
A.Update(true) assert(A.frame.arrow:IsShown() and A.frame.goal.text:find("Camp Taurajo"))
-- the step window says so as well, and the flight map marks the place
do
    local function rowOf(text) for _, row in ipairs(SW.rows) do if row:IsShown() and row.text.text == text then return row end end end
    local title = GF.L.TAKE_FLIGHT:format("Camp Taurajo")
    assert(T.NextRide().flight == 77 and T.NextRide().from == "Crossroads")
    for _, view in ipairs({ "full", "compact", "ultra" }) do
        S.Set("trackerView", view) SW.Read() assert(rowOf(title), "no flight in view " .. view)
        assert((rowOf(GF.L.FLIGHT_FROM:format("Crossroads")) ~= nil) == (view ~= "ultra"))
    end
    S.Set("trackerView", "full")
    local nodes = { { nodeID = 25, slotIndex = 1, state = 0, name = "Crossroads, The Barrens" }, { nodeID = 77, slotIndex = 3, state = 1, name = "Camp Taurajo, The Barrens" } }
    local oldMap, oldState, oldTicker, tick = C_TaxiMap, Enum.FlightPathState, C_Timer.NewTicker, nil
    C_TaxiMap, Enum.FlightPathState = { GetAllTaxiNodes = function() return nodes end }, { Current = 0, Reachable = 1, Unreachable = 2 }
    C_Timer.NewTicker = function(_, run) tick = run return { Cancel = function() tick = nil end } end
    TakeTaxiNode = function() end GF.Flights.Create() GF.FlightMark.Create() TakeTaxiNode = nil
    local function fire(event) for _, f in ipairs(ALL_FRAMES) do if f.scripts.OnEvent then pcall(f.scripts.OnEvent, f, event) end end end
    TaxiFrame = CreateFrame("Frame") local wrong, right = CreateFrame("Button", "TaxiButton1", TaxiFrame), CreateFrame("Button", "TaxiButton3", TaxiFrame)
    fire("TAXIMAP_OPENED") RunTimers() assert(tick) tick()
    local mark = GF.FlightMark.frame
    assert(mark and mark:IsShown() and mark:GetParent() == right and mark.label.text == "Camp Taurajo" and mark.mouse == false, "not marked")
    GF.StepWindow.isSmall = true tick() assert(not mark:IsShown(), "marked while paused") GF.StepWindow.isSmall = false tick() assert(mark:IsShown())
    do -- nothing takes off by itself unless the player wants it, and then only once, in time, with the money and without Shift
        local flown, shift, money, now = {}, false, 100, GetTime
        local oldShift, oldCost, oldMoney = IsShiftKeyDown, TaxiNodeCost, GetMoney
        TakeTaxiNode, IsShiftKeyDown, TaxiNodeCost, GetMoney = function(slot) flown[#flown + 1] = slot end, function() return shift end, function() return 50 end, function() return money end
        local function open(later) flown = {} fire("TAXIMAP_OPENED") if later then GetTime = function() return now() + later end end tick() tick() GetTime = now return #flown end
        assert(S.Get("flightAuto") == false and open() == 0, "took off by itself")
        S.Set("flightAuto", true) assert(open() == 1 and flown[1] == 3) assert(open(10) == 0, "much too late")
        GF.StepWindow.isSmall = true assert(open() == 0, "took off while paused") GF.StepWindow.isSmall = false
        money = 10 assert(open() == 0) money = 100 shift = true assert(open() == 0) shift = false
        S.Set("flightAuto", false) assert(open() == 0) TakeTaxiNode, IsShiftKeyDown, TaxiNodeCost, GetMoney = nil, oldShift, oldCost, oldMoney
        fire("TAXIMAP_OPENED") tick()
    end
    -- the newer flight map has pins instead of numbered buttons
    TaxiFrame:Hide() local pin = CreateFrame("Button") pin.taxiNodeData = { slotIndex = 3 }
    FlightMapFrame = CreateFrame("Frame") FlightMapFrame.EnumeratePinsByTemplate = function() return pairs({ [pin] = true }) end
    tick() assert(mark:IsShown() and mark:GetParent() == pin)
    -- nothing to mark: the point is out of reach, or the way needs no flight
    nodes[2].state = 2 fire("TAXIMAP_OPENED") tick() assert(not mark:IsShown())
    nodes[2].state = 1 fire("TAXIMAP_OPENED") tick() assert(mark:IsShown())
    fire("TAXIMAP_CLOSED") assert(not mark:IsShown() and not tick)
    C_TaxiMap, Enum.FlightPathState, C_Timer.NewTicker, TaxiFrame, FlightMapFrame, TaxiButton1, TaxiButton3 = oldMap, oldState, oldTicker, nil, nil, nil, nil
    MOCK_TAXI = true SW.Read() assert(not rowOf(title), "still told in the air") MOCK_TAXI = false
    RunTimers()
end
O.DrawMinimap() O.DrawWorldMap()
MOCK_TAXI = true look((crossroads.wx + taurajo.wx) / 2, (crossroads.wy + taurajo.wy) / 2, 1)
assert(T.Riding() and #T.legs == 2 and #T.stops == 1 and T.Waypoint() == T.target)
A.Update(true) assert(A.frame.medal:IsShown() and not A.frame.arrow:IsShown()) O.DrawMinimap()
MOCK_TAXI = false look(taurajo.wx, taurajo.wy, 1)
assert(not T.Riding() and #T.legs == 1 and T.legs[1].isFromPlayer)
-- the guide wants to fly to a place whose flight point is missing: there on foot, until it is found
do
    T.SetTarget(nil) RunTimers()
    GuideFusionRoutes.flights = nil
    local _, at = source.GetActive() local step = RXPNS.currentGuide.steps[at]
    local ratchet for _, p in ipairs(source.GetFlights()) do if p.flight == 80 then ratchet = p end end
    local fly = { tag = "fly", location = "RATCHET", text = "Fly to Ratchet", step = step } table.insert(step.elements, 1, fly)
    local tick, before = RXPNS.ActiveStepElementPostClick, T.Goal()
    RXPNS.ActiveStepElementPostClick = function(box) box:GetParent().element.skip = box:GetChecked() end
    look(crossroads.wx + 20, crossroads.wy, 1) T.Refresh() RunTimers()
    assert(ratchet.isMissing and T.Goal() ~= before and T.Goal().wx == ratchet.wx and T.Purpose() == T.Goal(), "still waits for the flight")
    assert(#T.legs == 1 and T.legs[1].mode == "walk" and #T.stops == 1, "not on foot")
    assert(source.GetStepLines(at)[1].text == GF.L.WALK_INSTEAD:format(ratchet.name))
    look(ratchet.wx + 5, ratchet.wy, 1) assert(not fly.skip and T.Goal().wx == ratchet.wx)
    GF.Flights.Discover() RunTimers() assert(fly.skip == true and T.Goal() == before, "not finished on arrival")
    -- nobody can tell: the guide is right
    fly.skip, GuideFusionRoutes.flights, RXPCData.flightPaths = nil, nil, {} assert(source.GetDetour() == nil)
    GuideFusionRoutes.flights = { points = {}, maps = { [1] = true } } assert(source.GetDetour())
    table.remove(step.elements, 1) RXPNS.ActiveStepElementPostClick, GuideFusionRoutes.flights = tick, nil
    RXPCData.flightPaths = { [25] = "Crossroads", [77] = "Camp Taurajo" } T.Refresh() RunTimers()
end
-- the guide expects the character at another flight master, but there is a flight from here as well
do
    local _, at = source.GetActive() local step = RXPNS.currentGuide.steps[at]
    local points = {} for _, p in ipairs(source.GetFlights()) do points[p.flight] = p end
    local kept, oldPaths, tick, active = step.elements, RXPCData.flightPaths, RXPNS.ActiveStepElementPostClick, RXPNS.activeWaypoints
    RXPNS.ActiveStepElementPostClick = function(box) box:GetParent().element.skip = box:GetChecked() end
    local org = points[23]
    local start = { tag = "goto", x = 45, y = 63, zone = 1454, arrow = true, wx = org.wx, wy = org.wy, instance = org.instance, step = step }
    local fly = { tag = "fly", location = "CAMP TAURAJO", text = "Fly to Camp Taurajo", step = step }
    step.elements, RXPNS.activeWaypoints = { start, { text = "Talk to somebody", textOnly = true }, fly }, { start }
    RXPCData.flightPaths = { [23] = "Orgrimmar", [25] = "Crossroads", [77] = "Camp Taurajo" }
    look(crossroads.wx + 20, crossroads.wy, 1) T.Refresh() RunTimers() RunTimers()
    assert(T.NextRide() and T.NextRide().flight == 77 and T.NextRide().from == "Crossroads", "flies to the start first")
    assert(T.Goal().wx == points[77].wx and T.Purpose().title:find("Camp Taurajo"))
    local rides = 0 for _, leg in ipairs(T.legs) do rides = rides + (leg.mode == "fly" and 1 or 0) end assert(rides == 1, "draws the flight twice")
    assert(source.ExplainAim()[1]:find("Camp Taurajo"))
    -- something else to do there, a start that is not known yet, or a destination that is not clear: as the guide says
    local task = { tag = "accept", questId = 1, text = "x", step = step } step.elements[4] = task
    assert(source.OpenFlight(step) == nil) task.completed = true assert(source.OpenFlight(step)) step.elements[4] = nil
    RXPCData.flightPaths[23] = nil assert(source.OpenFlight(step) == nil) RXPCData.flightPaths[23] = "Orgrimmar"
    fly.location = "A" assert(source.OpenFlight(step) == nil) fly.location = "CAMP TAURAJO"
    look(points[77].wx + 5, points[77].wy, 1) RunTimers() assert(fly.skip == true, "arrived, but the step stays")
    step.elements, RXPCData.flightPaths, RXPNS.ActiveStepElementPostClick, RXPNS.activeWaypoints = kept, oldPaths, tick, active
    T.Refresh() RunTimers()
end
-- the hearthstone of the step before is over: on foot to the place of this one
do
    local _, at = source.GetActive() local steps = RXPNS.currentGuide.steps local step, before = steps[at], steps[at - 1]
    local way, kept, active, old, own = S.Get("wayStyle"), before.elements, before.active, RXPNS.activeWaypoints, step.elements
    local other = way == "roads" and "fast" or "roads"
    local function reload() S.Set("wayStyle", S.Get("wayStyle") == way and other or way) T.Refresh() RunTimers() RunTimers() end
    local hs = { tag = "hs", text = "Hearth", step = before } before.elements, before.active = { hs }, true
    local org for _, p in ipairs(source.GetFlights()) do org = p.flight == 23 and p or org end
    local place = { tag = "goto", x = 45, y = 63, zone = 1454, arrow = true, wx = org.wx, wy = org.wy, instance = org.instance, step = step }
    step.elements, RXPNS.activeWaypoints = { place, { tag = "accept", questId = 1, text = "Accept it", step = step } }, { place }
    look(org.wx + 3000, org.wy, 1) reload()
    assert(T.Goal().mode == "hearth" and T.Goal().step == at, "the hearthstone is still to be used")
    A.Update(true) assert(A.frame.showsSign and A.frame.way.text == GF.L.MODE_hearth)
    look(org.wx + 90, org.wy, 1) RunTimers() assert(T.Goal().mode == "walk", "close by, but still the hearthstone")
    A.Update(true) assert(not A.frame.showsSign and A.frame.way.text ~= GF.L.MODE_hearth)
    look(org.wx + 3000, org.wy, 1) RunTimers() assert(T.Goal().mode == "hearth")
    hs.completed = true look(org.wx + 2990, org.wy, 1) RunTimers() assert(T.Goal().mode == "walk", "used, but still the hearthstone")
    hs.completed = nil look(org.wx + 3000, org.wy, 1) RunTimers() assert(T.Goal().mode == "hearth")
    before.active = nil look(org.wx + 2990, org.wy, 1) RunTimers() assert(T.Goal().mode == "walk" and T.Goal().kind == "accept", "its step is over")
    before.elements, before.active, step.elements, RXPNS.activeWaypoints = kept, active, own, old
    S.Set("wayStyle", other) reload() assert(S.Get("wayStyle") == way)
end
-- the first place of a step was reached: whatever asks for another look, the way does not lead back there
do
    local _, at = source.GetActive() local step = RXPNS.currentGuide.steps[at]
    local way, own, old = S.Get("wayStyle"), step.elements, RXPNS.activeWaypoints
    local other = way == "roads" and "fast" or "roads"
    local org for _, p in ipairs(source.GetFlights()) do org = p.flight == 23 and p or org end
    local function place(east, radius) return { tag = "goto", x = 45 + east / 100, y = 63, zone = 1454, arrow = true, radius = radius, parent = true,
        wx = org.wx, wy = org.wy - east, instance = org.instance, step = step } end
    local first, second = place(0, 30), place(900)
    step.elements, RXPNS.activeWaypoints = { first, second, { tag = "accept", questId = 1, text = "Accept it", step = step } }, { first, second }
    look(org.wx + 200, org.wy, 1) S.Set("wayStyle", other) T.Refresh() RunTimers() RunTimers()
    assert(T.Goal().wy == first.wy and T.Goal().step == at, "the first place is next")
    look(org.wx, org.wy, 1) RunTimers() assert(T.Goal().wy == second.wy, "does not go on")
    for _ = 1, 3 do T.Refresh() RunTimers() RunTimers() assert(T.Goal().wy == second.wy, "led back to the place that was reached") end
    A.Update(true) assert(A.frame.way.text ~= GF.L.ARRIVED)
    step.elements, RXPNS.activeWaypoints = own, old S.Set("wayStyle", way) T.Refresh() RunTimers() RunTimers()
end
-- a flight the guide knows nothing of: the line follows its real course
local FL = GF.Flights
Enum.FlightPathState = { Current = 0, Reachable = 1, Unreachable = 2 }
C_TaxiMap = { GetAllTaxiNodes = function() return { { nodeID = 25, slotIndex = 1, state = 0, name = "Crossroads" },
    { nodeID = 23, slotIndex = 2, state = 1, name = "Orgrimmar" }, { nodeID = 77, slotIndex = 3, state = 1, name = "Camp Taurajo" } } end }
TakeTaxiNode = function() end
GetNumRoutes = function() return 1 end TaxiGetNodeSlot = function(slot) return slot end
FL.Create()
for _, f in ipairs(ALL_FRAMES) do if f.scripts.OnEvent then pcall(f.scripts.OnEvent, f, "TAXIMAP_OPENED") end end
TakeTaxiNode(2)
local flight = FL.Current() assert(flight and flight.name == "Orgrimmar" and #flight.points > 3)
assert(#FL.Course(25, 77) > 3 and FL.Course(25, 25000) == nil)
local first, last = flight.points[1], flight.points[#flight.points]
assert(GF.Journey.Distance(first, crossroads) < 80, "course starts elsewhere")
MOCK_TAXI = true
for i = 2, #flight.points - 1 do
    look(flight.points[i].wx, flight.points[i].wy, 1, 2)
    assert(T.Riding() and T.Riding().title:find("Orgrimmar") and T.legs[1].mode == "fly" and T.legs[1].isFromPlayer, "lost the flight at " .. i)
    O.DrawMinimap(1)
    local dashes = 0 for _, l in ipairs(ALL_LINES) do if l.shown and l.parent.parent == Minimap then dashes = dashes + 1 end end
    local landing = GF.Journey.Distance(flight.points[i], last)
    assert(dashes > 0 or landing < 150, "no line on the minimap in flight, " .. landing)
end
assert(#T.legs > 1 and T.legs[2].mode == "walk", "nothing after the landing")
MOCK_TAXI = false look(last.wx, last.wy, 1) assert(not T.Riding())
-- by zeppelin to the other continent
local line for _, l in ipairs(GF.Transports) do if l.side == "H" and l.map == 1420 and l.course[1].instance == 1 then line = l end end
look(line.course[1].wx + 60, line.course[1].wy - 60, 1)
T.SetTarget(GF.Geo.NewTarget(1420, 0.61, 0.52, "Brill")) RunTimers()
assert(#T.legs == 3 and T.legs[2].mode == "ship")
O.DrawWorldMap()
look(line.course[1].wx, line.course[1].wy, 1) assert(not T.Riding())
for i, p in ipairs(line.course) do
    look(p.wx, p.wy, p.instance, 2)
    O.DrawMinimap(1)
    if i > 3 and i < #line.course - 2 then assert(T.Riding() and #T.legs == 2, "fell off the zeppelin at " .. i) end
end
local dock = line.course[#line.course]
look(dock.wx, dock.wy + 1, dock.instance) assert(not T.Riding() and #T.legs == 1 and T.legs[1].isFromPlayer)
T.SetTarget(nil)

-- the light on the line never leaves it, and the character stays free
local RP = GF.RoutePainter
local canvas = CreateFrame("Frame", nil, UIParent)
local bend = { { xs = { 0, 30, 30, 5 }, ys = { 0, 0, 33, 50 }, n = 4, mode = "walk", isCurrent = true } }
local bendPainter, seen = RP.New(canvas), 0
local function offLine(x, y)
    local best = 1e9
    for i = 2, 4 do
        local ax, ay, bx, by = bend[1].xs[i - 1], bend[1].ys[i - 1], bend[1].xs[i], bend[1].ys[i]
        local dx, dy = bx - ax, by - ay
        local t = math.max(0, math.min(1, ((x - ax) * dx + (y - ay) * dy) / (dx * dx + dy * dy)))
        best = math.min(best, math.sqrt((x - ax - dx * t) ^ 2 + (y - ay - dy * t) ^ 2))
    end
    return best
end
for _, mode in ipairs({ "walk", "fly" }) do
    bend[1].mode = mode
    for frame = 0, 60 do
        bendPainter:DrawLines(bend, 1, RP.Look(), { radius = 200, holes = { { x = 0, y = 0, radius = 11 } } })
        bendPainter:DrawMarks(bend, 1, RP.Look(), { radius = 200, holes = { { x = 0, y = 0, radius = 11 } } }, frame / 30)
        for _, l in ipairs(canvas.regions) do
            if l.kind == "line" and l.shown then
                seen = seen + 1
                local limit = l.fade and 3.1 or 0.6 -- soft ends reach into the neighbour
                assert(offLine(l.sx, l.sy) < limit and offLine(l.ex, l.ey) < limit, "off the line")
                assert(math.sqrt(((l.sx + l.ex) / 2) ^ 2 + ((l.sy + l.ey) / 2) ^ 2) >= 10.9, "covers the character")
            end
        end
    end
end
assert(seen > 500)
-- quick choice of guides
local GM = GF.GuideMenu
RXPNS.IsQuestTurnedIn = function() return false end
local oldLevel = UnitLevel UnitLevel = function() return 11 end
GM.Show()
local function menuRow(text) for _, r in ipairs(GM.menu.rows) do if r.text == text then return r end end error("no row " .. text) end
local names = {} for _, advice in ipairs(GF.Advisor.Recommend(source.GetGuides(), 11)) do
    assert(not names[advice.ref.name] and advice.ref.name ~= source.GetActive().name, "recommended twice") names[advice.ref.name] = true
end
assert(menuRow(GF.L.RECOMMENDED_GUIDES) and menuRow(GF.L.MORE_RECOMMENDED))
local wantedRow for _, series in ipairs(GM.menu.rows) do for _, r in ipairs(series.submenu and series.submenu() or {}) do if r.badge == "1-6" then wantedRow = r end end end
local soundsBefore = #SOUNDS_PLAYED
wantedRow.onClick() RunTimers() assert(source.GetActive().name:find("Durotar") and SOUNDS_PLAYED[soundsBefore + 1] == "start")
source.Activate(start) RunTimers()
GM.menu:Show((function() local r = {} for i = 1, 40 do r[i] = { text = "row " .. i, onClick = function() r.hit = i end } end longRows = r return r end)(), 30)
assert(GM.menu.offset > 0 and shownRows(GM.menu.buttons) == 18) GM.menu:ScrollTo(99) GM.menu.buttons[18]:Click() assert(longRows.hit == 40)
W:OpenRecommended() RunTimers() assert(W.mode == "guides" and W.category == "recommended")
W.frame:Hide() W.journey = nil W:OpenRecommended() RunTimers() assert(W.mode == "guides" and W.frame:IsShown())
-- what a guide brings stands in a box below its map, not in the list
do
    local D = W.detail
    for _, r in ipairs(W.list.rows) do assert(not (r.tail and r.tail:find("levels"))) end
    local texts = {} for _, c in ipairs(D.chips) do if c:IsShown() then texts[#texts + 1] = c.text and c.text:GetText() or c.label:GetText() end end
    local all = table.concat(texts, "|") assert(D.ref and (D.drawn == nil or all:find("%+%d+%.%d levels")), all)
    local width = D.width D.width = 200 D:Show(D.ref, D.drawn)
    local rowsOf = {} for _, c in ipairs(D.chips) do if c:IsShown() then local p = c.points[1] rowsOf[p[5]] = true assert(p[4] == 24 or p[4] + c:GetWidth() <= 200 - 24, "a box leaves the column") end end
    local n = 0 for _ in pairs(rowsOf) do n = n + 1 end assert(n >= 2) D.width = width D:Show(D.ref, D.drawn)
end
-- level ranges stand apart from the names
local n, range = GF.Theme.GuideName("52-52 Azshara") assert(n == "Azshara" and range == "52")
n, range = GF.Theme.GuideName("Attunements") assert(n == "Attunements" and range == nil)
W:ShowGuides() RunTimers()
assert(W.current:IsShown() and W.current.name.text:find("Durotar") and W.current.count.text:find("/"))
local running = 0 for _, r in ipairs(W.list.rows) do if r.isRunning then running = running + 1 end end assert(running == 1, "the running guide is not marked")
-- levels are never cut off, names of the rail fit it, tabs and buttons above the map as well
for _, b in pairs(W.modeTabs.buttons) do assert(b.label:GetStringWidth() <= b:GetWidth() - 4, "rail too narrow: " .. b.label.text) end
assert(W.viewTabs.frame:GetWidth() + W.scopeTabs.frame:GetWidth() + 90 <= W.canvas.width, "row above the map too full")
-- the search finds by name and series, nothing else, and ends with a category
W.search.box:SetText("durotar 6-10") W.search.box.scripts.OnTextChanged() assert(W.pageTitle.text == GF.L.SEARCH)
W.search.box:SetText("DUROTAR") W.search.box.scripts.OnTextChanged()
assert(#W.list.rows >= 3) for _, r in ipairs(W.list.rows) do assert(r.text:lower():find("durotar")) end
W.search.box:SetText("no such guide") W.search.box.scripts.OnTextChanged() assert(#W.list.rows == 1 and W.list.rows[1].isHint)
for _, key in ipairs({ "all", "yes", "no", "recommended" }) do W:ShowCategory(key) assert(W.query == "" and W.category == key and #W.list.rows > 0) end
-- what the picked guide is about, and the way to its map
W:ShowGuides() local D = W.detail assert(W.ref and D.frame:IsShown() and D.drawn == W.journey and D.map.drawnCount > 0 and D.map.pinCount == 0)
assert(tonumber(D.facts.steps.value.text) > 10 and tonumber(D.facts.quests.value.text) > 0 and D.facts.zones.value.text ~= "")
W.routeButton:Click() assert(W.mode == "stations" and W.canvas.frame:IsShown() and not D.frame:IsShown() and W.goalRows[W.goal])
W:ShowGuides() assert(not W.canvas.frame:IsShown() and not W.card:IsShown())
for _, b in ipairs(W.list.buttons) do assert(b.badge.label:GetStringWidth() + 4 <= b.badge:GetWidth(), "levels cut off") end
local badges = 0 for _, r in ipairs(W.list.rows) do if r.badge then badges = badges + 1 end end assert(badges > 0)
for _, advice in ipairs(GF.Advisor.Recommend(source.GetGuides(), 11)) do assert(advice.low <= 13 and advice.high >= 11) end
-- sounds of tasks and steps, silent when switched off or when jumping around
local function progress(name, step, done, kind, total)
    local before, line = #SOUNDS_PLAYED, { isDone = done, Toggle = function() end, text = "", sign = kind and { kind = kind } }
    SW.PlayProgress({ name = name, step = step, total = total or 99, steps = { { isMain = true, lines = { line } } } })
    return SOUNDS_PLAYED[before + 1]
end
assert(progress("X", 5, false) == nil and progress("X", 5, true) == "task" and progress("X", 6, false) == "step")
assert(progress("X", 40, false) == nil and progress("X", 3, false) == nil and progress("Y", 4, false) == nil)
assert(progress("Y", 5, false, "accept") == "step" and progress("Y", 6, false, "turnin") == "accept" and progress("Y", 6, true, "turnin") == "turnin")
assert(progress("Y", 6, false, "turnin") == "back" and progress("Y", 5, false) == "back" and progress("Y", 9, false, nil, 9) == nil)
assert(progress("Y", 9, false, nil, 9) == nil and progress("Z", 1, false) == "finished" and progress("Y", 4, false) == nil)
S.Set("soundSteps", false) assert(progress("Y", 5, false) == nil) S.Set("soundSteps", true)
S.Set("sounds", false) assert(progress("Y", 6, false) == nil) S.Set("sounds", true)
-- colours keep their strength: a hover wash stays a wash
do
    local wash = GF.Theme.Texture(UIParent, "BACKGROUND", nil, GF.Theme.colors.hover) local faint = wash:GetAlpha()
    GF.Motion.Light(wash, true) assert(faint < 0.2 and wash:GetAlpha() == faint, "hover colour too strong")
    GF.Motion.SetLight(wash, true) assert(wash:GetAlpha() == faint)
    SW.Refresh() assert(SW.list.ground:GetAlpha() <= SW.list.ground.strength)
end
-- the marked point stands out, all others step back until the mouse is over them
do
    W:Open(start) RunTimers() W:ShowMap() W:SetView("zone") local C = W.canvas local focus, aside = 0, 0
    for i = 1, C.pinCount do
        local pin = C.pins[i]
        if pin == C.pinOf[W.goal] then focus = focus + 1 assert(pin:GetAlpha() == 1)
        else aside = aside + 1 assert(pin:GetAlpha() < 0.5) pin.scripts.OnEnter() assert(pin:GetAlpha() == 1) pin.scripts.OnLeave() assert(pin:GetAlpha() < 0.5) end
    end
    assert(focus == 1 and aside > 0)
    -- only the ways to and from the marked point are bright, not the ones done before
    local nodes, before, after = W.journey.nodes, 0, 0
    for index = 1, #nodes do
        if nodes[index].kind ~= "path" and C.pinOf[index] then
            W:SeekToNode(index) assert(W.goal == index)
            local here = C.pinOf[index]
            local low, high = index - 1, index + 1
            while nodes[low] and (nodes[low].kind == "path" or C.pinOf[low] == here) do low = low - 1 end
            while nodes[high] and (nodes[high].kind == "path" or C.pinOf[high] == here) do high = high + 1 end
            for i = 1, C.drawnCount do
                local e = C.drawn[i]
                local isNear = e.index > low and e.index <= high
                assert(e.isLit == isNear and (e.line:GetAlpha() == 1) == isNear, "wrong way highlighted")
                if not isNear then before = before + (e.index <= low and 1 or 0) after = after + (e.index > high and 1 or 0) end
            end
        end
    end
    assert(before > 0 and after > 0)
end
-- RestedXP's numbers and lines leave the maps as long as GuideFusion shows the way there
do
    local removed = { world = 0, minimap = 0 }
    local stub = LibStub
    LibStub = setmetatable({}, { __index = stub, __call = function(_, name, ...)
        if name == "HereBeDragons-Pins-2.0" then
            return { RemoveAllWorldMapIcons = function(_, o) assert(o == RXPNS) removed.world = removed.world + 1 end,
                RemoveAllMinimapIcons = function(_, o) assert(o == RXPNS) removed.minimap = removed.minimap + 1 end }
        end
        return stub(name, ...)
    end })
    local line = CreateFrame("Button") line.lineData, line.render = {}, function() end
    local other = CreateFrame("Button")
    local getCanvas = WorldMapFrame.GetCanvas
    WorldMapFrame.GetCanvas = function() return { GetChildren = function() return other, line end } end
    S.Set("worldRoute", true) S.Set("minimapRoute", true) SW.TidyUp()
    assert(removed.world > 0 and removed.minimap > 0 and line:GetAlpha() == 0 and other:GetAlpha() == 1)
    removed.world, removed.minimap = 0, 0
    S.Set("minimapRoute", false) assert(removed.world > 0 and removed.minimap == 0)
    S.Set("worldRoute", false) removed.world = 0 SW.TidyUp() assert(removed.world == 0)
    S.Set("worldRoute", true) S.Set("minimapRoute", true)
    WorldMapFrame.GetCanvas, LibStub = getCanvas, stub
end
-- both arrows
do
    local A = GF.Arrow
    S.Set("arrowStyle", "simple") local small = A.frame.arrow:GetWidth()
    S.Set("arrowStyle", "crystal") assert(A.frame.arrow:GetWidth() > small)
end
-- own tooltips: hold their text and go with their owner
do
    local Tip, owner = GF.Tip, CreateFrame("Frame", nil, UIParent) owner:SetSize(20, 20)
    Tip:SetOwner(owner, "ANCHOR_LEFT") Tip:SetText("One") Tip:AddLine(("long "):rep(40)) Tip:Show() assert(Tip:IsShown())
    Tip:Hide() assert(not Tip:IsShown()) Tip:SetOwner(owner, "ANCHOR_TOP") Tip:Show() assert(not Tip:IsShown(), "empty tooltip")
end
-- choosing another guide leaves the old map until the new one is there, and draws it once
do
    W:ShowCategory("all") local D = W.detail local shownMap, other = D.drawn, nil assert(shownMap)
    for _, ref in ipairs(source.GetGuides()) do if ref.id ~= W.ref.id and ref.group == W.ref.group then other = ref break end end
    if other then
        local hides, old = 0, D.map.frame.Hide D.map.frame.Hide = function(f) hides = hides + 1 return old(f) end
        W:Open(other, "guides") RunTimers() D.map.frame.Hide = nil
        assert(hides == 0 and D.map.frame:IsShown() and D.drawn == W.journey and D.ref.id == other.id, "map flickers")
    end
end
-- the smallest view: every step can be finished
do
    local went = 0 local line = { text = "Go to X", isDone = false }
    local state = { name = "U", step = 3, total = 9, steps = { { isMain = true, lines = { line } } }, following = {} }
    S.Set("trackerView", "ultra") SW.Draw(state, {}) local row = SW.rows[1]
    assert(row.box:IsShown() and row.tip == GF.L.STEP_FINISH and row.onClick)
    line.Toggle = function() went = went + 1 end SW.Draw(state, {}) assert(row.box:IsShown() and not row.tip and not row.onClick)
    row.scripts.OnClick() assert(went == 1)
    -- what to do stands above its task, warnings and the rest are in the tooltip
    local open = { text = "X slain: 0/8", isDone = false, Toggle = line.Toggle, sign = { kind = "complete" } }
    state.steps[1].lines = { { text = "Kill X", isDone = false }, { text = "Beware of Y", isHint = true, isDone = false }, open, { text = "Z: 0/3", isDone = false, Toggle = line.Toggle } }
    SW.Draw(state, {}) assert(SW.rows[1].text:GetText() == "Kill X" and SW.rows[2].text:GetText():find("X slain") and shownRows(SW.rows) == 2 and SW.rows[2].line == open)
    assert(SW.frame.meta:GetText():find("3 / 9", 1, true) and SW.frame.meta:GetText():find("+1 open", 1, true) and table.concat(SW.rows[2].about, "|"):find("Beware of Y"))
    SW.rows[2].scripts.OnEnter() assert(GF.Tip:IsShown()) SW.rows[2].scripts.OnLeave() assert(not GF.Tip:IsShown())
    state.steps[1].lines = { line }
    line.isDone = true SW.Draw(state, {}) assert(row.tip == GF.L.STEP_FINISH) S.Set("trackerView", "full") SW.signature = nil SW.Read()
end
-- the bar with the levels: what reaches into the range is listed, in open groups
do
    local F = W.levelFilter W:ShowCategory("recommended") assert(not F.frame:IsShown() and W.wishTabs.frame:IsShown())
    W:ShowCategory("all") assert(F.frame:IsShown() and not W.wishTabs.frame:IsShown() and not F.cross:IsShown())
    local function listed() local n = 0 for _, r in ipairs(W.list.rows) do if r.badge then n = n + 1 local low, high = r.badge:match("(%d+)%-?(%d*)") low = tonumber(low) high = tonumber(high) or low assert(low <= 12 and high >= 11, r.badge) end end return n end
    F:Set(11, 12) assert(W.levelFrom == 11 and W.levelTo == 12 and F.cross:IsShown()) local n = listed() assert(n > 0 and n < #source.GetGuides())
    local g for _, r in ipairs(W.list.rows) do if r.isGroup then g = r break end end g.onClick() assert(listed() < n)
    F:Set(59, 59) assert(listed() == 0 and W.list.rows[1].isHint)
    F.cross:Click() assert(not W.levelFrom and not W.levelTo and not F.cross:IsShown() and F.from == 1 and F.to == 60)
    -- dragging: the nearest handle follows, both stay in order and inside the bar
    local bar = F.bar local left = bar:GetLeft()
    local function at(level) MOCK_X = left + F:Position(level) end
    at(20) bar.scripts.OnMouseDown(bar, "LeftButton") assert(F.held == "from" and F.from == 20) at(35) bar.scripts.OnUpdate(bar, 1) assert(W.levelFrom == 35)
    MOCK_X = left - 500 bar.scripts.OnUpdate(bar, 0.01) assert(F.from == 1 and W.levelFrom == 35) bar.scripts.OnMouseUp(bar) assert(not W.levelFrom and not F.held)
    at(50) bar.scripts.OnMouseDown(bar, "LeftButton") assert(F.held == "to") MOCK_X = left + 5000 bar.scripts.OnUpdate(bar, 1) assert(F.to == 60) at(1) bar.scripts.OnUpdate(bar, 1) assert(F.to == 1 and F.from == 1) bar.scripts.OnMouseUp(bar)
    at(30) bar.scripts.OnMouseDown(bar, "LeftButton") assert(F.held == "to" and F.to == 30) bar.scripts.OnMouseUp(bar)
    bar.scripts.OnMouseWheel(bar, 1) assert(W.levelTo == 31) F:Set(60, 60) at(10) assert(F:Nearest(F:CursorX()) == "from") F.cross:Click() MOCK_X = 0
end
-- the own level stands out in the range, unless a handle beside it needs the room
do
    local F, saved = W.levelFilter, UnitLevel UnitLevel = function() return 25 end
    F:Set(1, 60) assert(F.own.mark.shown and F.value:GetText() == GF.L.FILTER_ALL)
    F:Set(24, 60) assert(F.own.mark.shown and F.value:GetText() == "24-60")
    F:Set(25, 60) assert(not F.own.mark.shown and F.handles.from.disc.color[1] == GF.Theme.colors.bright[1])
    F:Set(25, 25) assert(F.value:GetText() == "25")
    F:Set(1, 60) UnitLevel = saved
end
-- no levels known: a dash in the box, for guides only
do
    local text, badge = GF.Theme.Text(UIParent, "body", GF.Theme.colors.text), GF.Theme.Badge(UIParent)
    GF.Theme.SetGuide(text, badge, "Attunements", 200, { id = "none", sourceId = "x", name = "Attunements" }) assert(badge:IsShown() and badge.label.text == "-")
    GF.Theme.SetGuide(text, badge, "GuideFusion", 200) assert(not badge:IsShown())
end
-- the logo stands in every area but the small view
for _, key in ipairs({ "guides", "stations", "dungeons", "settings" }) do W.modeTabs.buttons[key]:Click() RunTimers() assert(W.brand:IsShown(), "no logo in " .. key) end
W.modeTabs.buttons.guides:Click() RunTimers()
do -- what the versions brought: every one can be read to its end
    W.modeTabs.buttons.news:Click() RunTimers() local page, notes = W.news, GF.ReleaseNotes
    assert(not W.modeTabs.buttons.place and W.modeTabs.buttons.news.isSelected and W.area == "news" and page.frame:IsShown())
    assert(W.pageTitle:IsShown() and W.pageTitle:GetText() == GF.L.NEWS_TITLE:format(notes[1].version) and #W.side.rows == #notes + 1)
    assert(not W.search:IsShown() and not W.list.frame:IsShown() and not W.detail.frame:IsShown() and not W.footer:IsShown() and not W.settings.frame:IsShown())
    for i, release in ipairs(notes) do
        W.side.rows[i + 1].onClick() local sheet = page.sheets[release.version]
        assert(sheet:IsShown() and page.offset == 0 and sheet.height > 40, release.version)
        page:ScrollTo(99999) assert(page.offset == math.max(0, sheet.height - page.height) and page.bar.frame:IsShown() == (sheet.height > page.height))
    end
    local long for _, r in ipairs(notes) do long = long or page.sheets[r.version].height > page.height and r or nil end W:ShowNews(long) page.frame.scripts.OnMouseWheel(page.frame, -1) assert(page.offset > 0) page.frame.scripts.OnMouseWheel(page.frame, 1) assert(page.offset == 0)
    W.modeTabs.buttons.settings:Click() RunTimers() assert(not page.frame:IsShown() and W.settings.frame:IsShown())
    W.modeTabs.buttons.news:Click() W:SetCompact(true) RunTimers() assert(not page.frame:IsShown()) W:SetCompact(false) RunTimers()
    W.modeTabs.buttons.news:Click() assert(page.frame:IsShown()) W.modeTabs.buttons.guides:Click() RunTimers() assert(not page.frame:IsShown() and W.search:IsShown())
end
-- every setting explains itself
for _, page in ipairs(S.PAGES) do for _, group in ipairs(page.groups) do for _, item in ipairs(group.items) do
    assert(rawget(GF.L, "SET_" .. item.key .. "_HINT") or GF.L["SET_" .. item.key .. "_HINT"], "no explanation for " .. item.key)
end end end
-- button at the minimap
local MB = GF.MinimapButton MB.Create()
assert(MB.frame:IsShown() and MB.frame.icon.file:find("emblem%-round") and MB.frame.border:IsShown())
MOCK_X, MOCK_Y = 100, 300 MB.frame.scripts.OnDragStart() MB.frame.scripts.OnUpdate() MB.frame.scripts.OnDragStop()
assert(math.abs(GuideFusionDB.minimapAngle - 90) < 0.01 and MB.frame.scripts.OnUpdate == nil)
S.Set("minimapButton", false) assert(not MB.frame:IsShown()) S.Set("minimapButton", true) MOCK_X, MOCK_Y = 0, 0
UnitLevel = oldLevel
W.wholeJourney = false W:Open(start) RunTimers()

-- a sign on the world map opens its step, fights can hide the window
W.frame:Hide() W:ShowStep(nodes[goal + 2].step) RunTimers()
assert(W.frame:IsShown() and W.journey.nodes[(GF.Journey.Locate(W.journey, W.time))].step == nodes[goal + 2].step)
S.Set("windowCombat", true)
W.frame.scripts.OnEvent(W.frame, "PLAYER_REGEN_DISABLED") assert(not W.frame:IsShown())
W.frame.scripts.OnEvent(W.frame, "PLAYER_REGEN_ENABLED") assert(W.frame:IsShown())

-- movements: soft with them, at once without, nothing is left half way
local M = GF.Motion S.Set("motion", true)
local function wait(seconds) for _ = 1, math.ceil(seconds / 0.02) do M.Update(0.02) end end
GuideFusion_Toggle() assert(W.frame:IsShown() and W.isClosing) wait(1) assert(not W.frame:IsShown() and not W.isClosing)
GuideFusion_Toggle() assert(W.frame:IsShown() and W.frame:GetAlpha() == 0) wait(1) assert(W.frame:GetAlpha() == S.Get("windowAlpha") / 100)
GuideFusion_Toggle() M.Update(0.02) GuideFusion_Toggle() wait(1) assert(W.frame:IsShown() and W.frame:GetAlpha() == S.Get("windowAlpha") / 100, "opened again while closing")
W:ShowCategory("all") wait(1) local mark = W.side.marker local before = mark.nowAt
W:ShowCategory("recommended") M.Update(0.02) assert(mark.nowAt < before and mark.nowAt > mark.at) wait(1) assert(mark.nowAt == mark.at)
W.list:ScrollTo(0) assert(W.list.frame:GetAlpha() == 1)
local bar = GF.Theme.Bar(UIParent, 200, 3) bar:SetShare(0.5) assert(bar.fill:GetWidth() < 5) wait(1) assert(bar.fill:GetWidth() == 100)
local knobTest = 0 M.Run("x", 1, function(p) knobTest = p end) wait(0.5) assert(knobTest > 0.5 and knobTest < 1) S.Set("motion", false) wait(1) assert(knobTest == 1)
-- a finished task lights up once
S.Set("motion", true)
local task = { text = "Slay 3/8", Toggle = function() end } local shown = { name = "Q", step = 3, total = 9, steps = { { isMain = true, lines = { task } } }, following = {} }
SW.Draw(shown, {}) SW.ShowProgress(shown, false) local lit for _, r in ipairs(SW.rows) do if r:IsShown() and r.line == task then lit = r.flash end end
assert(lit and not lit:IsShown()) task.text, task.isDone = "Slay 8/8", true SW.Draw(shown, {}) SW.ShowProgress(shown, false) assert(lit:IsShown())
wait(1) assert(not lit:IsShown()) SW.ShowProgress(shown, false) assert(not lit:IsShown())
S.Set("motion", false) SW.signature = nil SW.Read()

do -- a step whose places are all of second rank, or that names none, does not send the arrow on to the next one
    local ref, before, oldStep = source.GetActive(), RXPNS.currentGuide, STEP
    local process = RXPNS.ProcessGuideTable
    local function place(x, y, low, arrow) return { tag = "waypoint", zone = 1411, x = x, y = y, arrow = arrow, lowPrio = low } end
    local hunt = { tag = "complete", questId = 788, text = "Mottled Boar slain: 0/10" }
    local function read(first)
        RXPNS.ProcessGuideTable = function(g) local p = {} for k, v in pairs(g) do p[k] = v end p.steps = { { elements = first }, { elements = { place(70, 70, nil, true), { tag = "complete", questId = 1, text = "x: 0/1" } } } } return p end
        local chapter = source.ReadChapter(ref) RXPNS.ProcessGuideTable = process return chapter.nodes
    end
    local nodes = read({ place(40, 41, nil, nil), place(44, 62, "0", true), place(45, 63, "0", true), hunt })
    assert(#nodes == 2 and nodes[1].step == 1 and nodes[1].kind == "complete" and math.abs(nodes[1].y - 0.62) < 1e-6)
    nodes = read({ place(40, 41, nil, nil), hunt }) assert(#nodes == 2 and math.abs(nodes[1].y - 0.41) < 1e-6)
    nodes = read({ place(44, 62, "0", true), place(50, 51, nil, true), hunt }) assert(#nodes == 2 and math.abs(nodes[1].y - 0.51) < 1e-6)
    nodes = read({ hunt }) assert(#nodes == 1 and nodes[1].step == 2)
    do -- several places: the arrow goes on with RestedXP, and never to what runs alongside
        local first, second, done = place(40, 41, nil, true), place(44, 62, nil, true), { tag = "complete", questId = 2, text = "y: 1/1", completed = true }
        local step, other, beside = { elements = { first, second, hunt } }, {}, place(60, 60, nil, true)
        local way = RXPNS.activeWaypoints
        for i, e in ipairs({ first, second, beside }) do e.step, e.instance, e.wx, e.wy = i < 3 and step or other, 1, i * 100, i * 100 end
        STEP = 1 RXPNS.currentGuide = setmetatable({ steps = { step } }, { __index = before })
        RXPNS.activeWaypoints = { beside, first, second } assert(source.GetAim().wx == 100)
        first.parent = done assert(source.GetAim().wx == 200, "a task that is done") first.parent = true
        first.skip = true assert(source.GetAim().wx == 200, "a place that is reached") assert(source.GetAim().step == 1)
        RXPNS.activeWaypoints = { beside } assert(source.GetAim().wx == 200, "the last place stays") first.skip = nil
        RXPNS.activeWaypoints = { beside, first, second } first.lowPrio = true assert(source.GetAim().wx == 200)
        second.lowPrio = true assert(source.GetAim().wx == 100) RXPNS.activeWaypoints = way
        assert(#T.Explain() >= 3)
    end
    if GF.QuestData.IsAvailable() then
        STEP = 1 RXPNS.currentGuide = setmetatable({ steps = { { elements = { hunt } } } }, { __index = before })
        local aim = source.GetAim() assert(aim and aim.step == 1 and aim.map == 1411 and aim.wx and aim.kind == "complete" and source.IsSameAim(aim, source.GetAim()))
        hunt.completed = true assert(not source.GetAim()) hunt.completed = nil
        RXPNS.currentGuide.steps[1].elements[2] = place(44, 62, "0", true) assert(not source.GetAim(), "the guide knows a place")
        RXPNS.currentGuide.steps[1].elements[2] = nil
        local wait = GF.Wait.Step GF.Wait.Step = function() return 1 end assert(not source.GetAim()) GF.Wait.Step = wait
    end
    RXPNS.currentGuide, STEP = before, oldStep
    -- with a real guide: the goal moves along inside the step, and back to the node that knows what is to be done there
    local found
    for i, step in ipairs(before.steps) do
        local list = {}
        for _, e in ipairs(step.elements) do if e.tag == "goto" and e.arrow and not e.lowPrio and e.wx then list[#list + 1] = e end end
        if #list > 1 and not step.completewith and list[1].wx ~= list[2].wx then
            STEP = i local way = RXPNS.activeWaypoints
            for _, n in ipairs({ 1, 2, 1 }) do
                RXPNS.activeWaypoints = { list[n] } list[n].step = step T.Refresh() RunTimers()
                local goal = T.OwnGoal() assert(goal and goal.step == i and goal.wx == list[n].wx and not goal.isOnRoute, i)
            end
            RXPNS.activeWaypoints, found = way, true assert(#T.Explain() > 4) break
        end
    end
    assert(found)
    do -- reaching a place leads on to the next one of the same task, over a reload too, and never beyond the last
        local function at(n, parent, low) local e = place(40 + n, 60, low, true) e.wx, e.wy, e.instance, e.parent, e.radius = n * 1000, 0, 1, parent, n < 3 and 30 or nil return e end
        local one, two = { tag = "complete", questId = 1, text = "a: 0/1" }, { tag = "complete", questId = 2, text = "b: 0/1" }
        local p1, p2, p3, q1 = at(1, one), at(2, one), at(3, one), at(4, two)
        local step = { elements = { p1, p2, p3, one, q1, two } } local way = RXPNS.activeWaypoints
        STEP = 1 RXPNS.activeWaypoints = {} GuideFusionRoutes.passed = nil
        RXPNS.currentGuide = setmetatable({ steps = { step, { elements = {} } } }, { __index = before })
        local function aim() return source.GetAim().wx / 1000 end
        assert(aim() == 1 and source.GetAim().reach == 30 and source.PassPlace() and aim() == 2 and source.PassPlace() and aim() == 3)
        assert(source.GetAim().reach == 12 and not source.PassPlace() and aim() == 3, "the first task is still open")
        assert(GuideFusionRoutes.passed.places[1] and not GuideFusionRoutes.passed.places[3])
        one.completed = true assert(aim() == 4 and not source.PassPlace() and aim() == 4) one.completed = nil
        STEP = 2 source.GetAim() STEP = 1 assert(aim() == 1, "a step begun anew starts at its first place")
        for _, e in ipairs({ p1, p2, p3, q1 }) do e.parent, e.lowPrio = true, "0" end
        assert(source.PassPlace() and source.PassPlace() and source.PassPlace() and aim() == 4 and not source.PassPlace())
        -- a place on the way is left out where the character would have to turn back for it (Xavaric, seen in the game)
        local oldIndoors = IsIndoors IsIndoors = function() return false end local lib = GF.World.Library() local was = lib.GetPlayerWorldPosition
        local entrance, camp = at(1, nil), at(2, nil)
        entrance.wx, entrance.wy, camp.wx, camp.wy = 0, 0, 161, 115
        step.elements = { entrance, camp, two } two.completed = nil GuideFusionRoutes.passed = nil
        local function from(x, y) lib.GetPlayerWorldPosition = function() return x, y, 1 end return source.GetAim().wx == 0 and "entrance" or "camp" end
        assert(from(-800, 0) == "entrance" and from(-100, -100) == "entrance", "needed when coming from there")
        assert(from(207, -109) == "camp", "leads back to a place behind the character") assert(from(150, 60) == "camp")
        assert(from(-60, -20) == "entrance", "back on the way") assert(from(207, -109) == "camp")
        IsIndoors = function() return true end assert(from(207, -109) == "entrance", "caves have bends") IsIndoors = function() return false end
        camp.wx, camp.wy = 20, 20 assert(from(40, 30) == "entrance", "a short bend") camp.wx, camp.wy = 161, 115
        local more, last = at(3, nil), at(4, nil) step.elements = { entrance, camp, more, last, two } assert(from(207, -109) == "entrance", "a round to walk")
        -- ... and with a round of places around somebody who stands at one spot only, the spot itself is the goal
        do
            local available, whereIs, orders, objectives, target = GF.QuestData.IsAvailable, GF.QuestData.ObjectiveIn, GF.QuestData.Orders, GF.QuestData.Objectives, GF.Geo.NewTarget
            local only, kill = true, { tag = "complete", questId = 999001, text = "Xavaric slain: 0/1" }
            GF.QuestData.IsAvailable = function() return true end GF.QuestData.ObjectiveIn = function() return 1 end
            GF.QuestData.Objectives = function() return { { kind = "kill", name = "Xavaric", place = { map = 1448, x = 39, y = 22, isOnly = only } } } end
            GF.Geo.NewTarget = function() return { wx = 165, wy = 110, instance = 1 } end
            local a, b, c, white, spot = at(1, nil), at(2, nil), at(3, nil), at(4, nil), at(5, nil)
            for e, xy in pairs({ [a] = { 400, 0 }, [b] = { 500, 100 }, [c] = { 300, -200 }, [white] = { 0, 0 }, [spot] = { 161, 115 } }) do e.wx, e.wy = xy[1], xy[2] end
            white.parent = { text = "another line" } step.elements = { kill, a, b, c, white, spot, { tag = "accept", questId = 999002, text = "Flute" } }
            local function aimed(x, y) lib.GetPlayerWorldPosition = function() return x, y, 1 end return source.GetAim() end
            GuideFusionRoutes.passed = { guide = tostring(before.key or before.name), step = 1, places = { [2] = true, [3] = true, [4] = true } }
            assert(aimed(314, -35).wx == 161, "leads past the one who is looked for") assert(not source.PassPlace(), "stays there")
            assert(aimed(161, 110).wx == 161 and not source.PassPlace()) kill.completed = true assert(aimed(161, 110).wx == 161, "goes away while there is something to take") kill.completed = nil
            assert(aimed(-800, -500).wx == 0, "the entrance helps from there") GuideFusionRoutes.passed = nil
            assert(aimed(314, -35).wx == 161)
            GF.QuestData.IsAvailable, GF.QuestData.ObjectiveIn, GF.QuestData.Orders, GF.QuestData.Objectives, GF.Geo.NewTarget = available, whereIs, orders, objectives, target
        end
        -- enemies with many spots: to the closest place among them, never away from there (Warpwoods in Felwood, seen in the game)
        do
            local Q = GF.QuestData local available, whereIs, objectives, spots = Q.IsAvailable, Q.ObjectiveIn, Q.Objectives, Q.Spots
            local amber, other = { tag = "complete", questId = 999003, text = "Blood Amber: 0/15" }, { tag = "turnin", text = "Hand in" }
            Q.IsAvailable = function() return true end Q.ObjectiveIn = function() return 1 end
            Q.Objectives = function(id) return { { kind = "item", name = "Blood Amber", place = { map = 1448, x = 55, y = 19, isOnly = false } } } end
            Q.Spots = function() local list = {} for i = 0, 10 do list[#list + 1] = { wx = 1000 + i * 30, wy = 0, instance = 1, zone = 1448, x = 50 + i, y = 20 } end return list end
            local road, gate, west, east, giver = at(1, nil), at(2, nil), at(3, nil), at(4, nil), at(5, other)
            for e, xy in pairs({ [road] = { 0, 0 }, [gate] = { 900, 0 }, [west] = { 1000, 10 }, [east] = { 1300, 10 }, [giver] = { 1150, 0 } }) do e.wx, e.wy, e.radius = xy[1], xy[2], nil end
            step.elements = { road, gate, west, east, amber, giver, other } GuideFusionRoutes.passed = nil
            local function aimed(x, y) lib.GetPlayerWorldPosition = function() return x, y, 1 end return source.GetAim().wx end
            assert(aimed(-500, 0) == 0, "the way there") assert(aimed(20, 0) == 900, "leads back to the road, 20 yards behind")
            assert(aimed(950, 20) == 1000, "leads away from the enemies") assert(aimed(1290, 0) == 1300, "not the closest one")
            assert(source.PassPlace() and aimed(1290, 0) == 1000, "the round goes on")
            -- all places among them are reached and the guide goes on elsewhere: from spot to spot, and round again
            local far = at(6, nil) far.wx, far.wy, far.radius = 600, 200, nil step.elements = { road, gate, west, east, far, amber, giver, other }
            GuideFusionRoutes.passed = { guide = tostring(before.key or before.name), step = 1, places = { true, true, true, true } }
            local clock, now = GetTime, GetTime() GetTime = function() return now end
            assert(aimed(1100, 0) ~= 600 and not source.PassPlace(), "leads away while something is missing")
            local visited, x = {}, 1010 for i = 1, 11 do local to = aimed(x, 0) assert(to >= 1000 and to <= 1300 and to ~= x) visited[to] = true x = to now = now + 5 end
            local count = 0 for _ in pairs(visited) do count = count + 1 end assert(count >= 9, count)
            for i = 1, 20 do local to = aimed(x, 0) assert(to >= 1000 and to <= 1300 and to ~= x, "no more spots") x = to now = now + 5 end
            assert(source.GetAim().kind == "complete" and source.ExplainAim()[1]:find("spot to spot", 1, true))
            IsIndoors = function() return true end assert(aimed(1010, 0) >= 1000, "leads away indoors") IsIndoors = function() return false end
            -- the same as an item to collect, and where nothing was known at first
            local item, known = { tag = "collect", id = 12345, questId = 999003, text = "Blood Amber: 3/15" }, false
            local itemSpots = Q.ItemSpots Q.ItemSpots = function() return known and Q.Spots() or {} end
            step.elements[6] = item assert(aimed(-500, 0) == 600) known = true now = now + 11 assert(aimed(1100, 0) >= 1000, "items to collect")
            Q.ItemSpots, step.elements[6] = itemSpots, amber
            assert(aimed(-500, 0) == 600, "from far away the guide leads") GetTime = clock
            assert(table.concat(source.ExplainAim(), "|"):find("among them", 1, true))
            GuideFusionRoutes.passed = nil IsIndoors = function() return true end assert(aimed(1290, 0) == 0, "caves keep the order") IsIndoors = function() return false end
            -- several kinds of enemies: the closest one, whatever the order of the lines
            local den = { tag = "complete", questId = 999004, text = "Den Watcher slain: 0/8" }
            Q.Spots = function(o) local list, base = {}, o.name == "den" and 2000 or 2200 for i = 0, 3 do list[#list + 1] = { wx = base + i * 30, wy = 0, instance = 1, zone = 1448, x = base / 100 + i, y = 20 } end return list end
            Q.Objectives = function(id) return { { kind = "kill", name = id == 999004 and "den" or "path" } } end
            local first = { tag = "complete", questId = 999005, text = "Pathfinder slain: 0/8" } GuideFusionRoutes.passed = nil
            step.elements = { { text = "Kill them all" }, first, den } assert(aimed(1960, 0) == 2000, "goes past enemies that count as well")
            den.completed = true assert(aimed(1960, 0) == 2200) den.completed = nil
            assert(aimed(900, 0) == 2000, "without any other place the way leads there from everywhere")
            assert(table.concat(source.ExplainAim(), "|"):find("quest 999004: ", 1, true))
            -- the step has no place of its own: the arrow must not show the text of the next one
            local whole, number = RXPNS.currentGuide, nil
            for i, each in ipairs(before.steps) do
                local hasNode = false for _, e in ipairs(each.elements) do hasNode = hasNode or e.tag == "goto" or e.tag == "waypoint" or e.tag == "groundgoto" end
                if (each.completewith or not hasNode) and i > 1 and i < #before.steps - 5 then number = i break end
            end
            local steps = {} for i, each in ipairs(before.steps) do steps[i] = each end steps[assert(number, "no step without a place")] = step
            RXPNS.currentGuide, STEP = setmetatable({ steps = steps }, { __index = before }), number
            T.Refresh() RunTimers()
            local purpose = T.Purpose() assert(purpose and GF.Arrow.GoalText(purpose) == "Kill them all", purpose and GF.Arrow.GoalText(purpose) or "nothing")
            RXPNS.currentGuide, STEP = whole, 1
            Q.IsAvailable, Q.ObjectiveIn, Q.Objectives, Q.Spots = available, whereIs, objectives, spots
        end
        lib.GetPlayerWorldPosition = was IsIndoors = oldIndoors
        RXPNS.currentGuide, RXPNS.activeWaypoints, GuideFusionRoutes.passed = before, way, nil
    end
    do -- objectives the guide only mentions for those who have the quest (Threat of the Winterfall, seen in the game)
        local Q, oldOn, frame, way = GF.QuestData, RXPNS.IsOnQuest, RXPNS.RXPFrame, RXPNS.activeWaypoints
        local missing, name, start, hasQuest, isOpen = Q.IsMissing, Q.Name, Q.Start, false, true
        Q.IsMissing = function() return isOpen and not hasQuest end Q.Name = function() return "Threat" end Q.Start = function() return { name = "Donova", map = 1452, x = 31, y = 45 } end
        RXPNS.IsOnQuest = function() return hasQuest end
        local function kill(n) return { tag = "complete", questId = 999010, text = "Foe " .. n .. ": 0/8", textOnly = true, flags = 3, completed = true, skip = true } end
        local flask = { tag = "collect", id = 12771, questId = 999011, text = "Flask: 0/1" }
        local step = { active = true, index = 1, elements = { { text = "Kill them", textOnly = true }, kill(1), kill(2), flask } }
        STEP, RXPNS.currentGuide = 1, setmetatable({ steps = { step } }, { __index = before }) RXPNS.RXPFrame = setmetatable({ activeSteps = { step } }, { __index = frame })
        local function shown() local t = {} for _, l in ipairs(source.GetState(0).steps[1].lines) do t[#t + 1] = l.text end return table.concat(t, "|") end
        assert(shown() == "Kill them|Flask: 0/1|" .. GF.L.QUEST_OPTIONAL:format("Threat", "Donova"), shown())
        isOpen = false assert(shown() == "Kill them|Flask: 0/1", "a quest that is done or not open yet") isOpen = true
        hasQuest = true for i = 2, 3 do step.elements[i].completed, step.elements[i].skip = nil, nil end assert(shown():find("Foe 1: 0/8", 1, true) and not shown():find("Donova", 1, true))
        hasQuest = false assert(source.GetState(0).steps[1].lines[2].isInfo, "the strip must not ask for it")
        step.elements[2] = { tag = "complete", questId = 999010, text = "Foe: 8/8", completed = true, flags = 0 } assert(shown():find("8/8", 1, true), "what is done stays")
        Q.IsMissing, Q.Name, Q.Start, RXPNS.IsOnQuest, RXPNS.RXPFrame, RXPNS.currentGuide, RXPNS.activeWaypoints = missing, name, start, oldOn, frame, before, way
    end
    do -- walking there is enough
        local lib, was = GF.World.Library(), nil
        for i, step in ipairs(before.steps) do
            local list = {}
            for _, e in ipairs(step.elements) do if e.tag == "goto" and e.arrow and not e.lowPrio and e.wx then list[#list + 1] = e end end
            if #list > 1 and not step.completewith and list[1].parent == list[2].parent and math.abs(list[1].wx - list[2].wx) > 100 then
                STEP = i T.Refresh() RunTimers() assert(T.OwnGoal().wx == list[1].wx)
                was = lib.GetPlayerWorldPosition lib.GetPlayerWorldPosition = function() return list[1].wx + 3, list[1].wy, list[1].instance end
                T.Look() RunTimers() assert(T.OwnGoal().wx == list[2].wx, "stays at a place that is reached")
                lib.GetPlayerWorldPosition = was break
            end
        end
        assert(was)
    end
    STEP = oldStep T.Refresh() RunTimers()
end

-- the place of a step becomes known later, or changes without a word from the guide addon: the arrow finds out by itself
do
    local T, here, ref, step = GF.Trip, PLAYER_AT, GF.Sources.GetActive() local source = GF.Sources.Get(ref.sourceId)
    local get, find, travel, said = source.GetAim, GF.Router.Find, GF.Travel.Find, nil T.SetTarget(nil)
    PLAYER_AT = { 0, 0, 1 } source.GetAim = function() return said end
    local function at(wx, reach) return { map = 1411, x = wx / 1000, y = 0.5, wx = wx, wy = 0, instance = 1, mode = "walk", kind = "complete", step = step, chapter = 1, title = "Goal " .. wx, reach = reach } end
    local function pass() for _ = 1, 3 do clock = clock + 1.1 T.Look() RunTimers() end end
    T.Refresh() RunTimers() local before = T.OwnGoal() assert(not before or before.wx ~= 300)
    said = at(300) pass() assert(T.OwnGoal().wx == 300, "the arrow does not learn that the place is known now")
    said = at(400) pass() assert(T.OwnGoal().wx == 400, "the arrow stays at the place of a task that is done")
    local revision = T.revision T.Refresh() RunTimers() assert(T.revision == revision, "starts anew although nothing changed")
    -- no way on foot, and the planner has its answer at once: a new place is searched from all the same
    local searches = 0
    GF.Router.Find = function(_, _, done) searches = searches + 1 C_Timer.After(0, function() done(nil) end) return function() end end
    GF.Travel.Find = function(_, _, done) done(nil) return function() end end
    said = at(500) pass() local first = searches assert(first > 0)
    PLAYER_AT = { 0, 100, 1 } clock = clock + 10 pass() assert(searches > first and not T.IsSearching(), "never looks for a way again")
    -- the hearthstone: at the goal a moment ago, now in another part of the world and standing still there
    local A = GF.Arrow local function text() A.Update(true) return A.frame.way:GetText() end
    GF.Router.Find = function(from, to, done) C_Timer.After(0, function() done({ from, to }, 1, 400) end) return function() end end
    PLAYER_AT = { 480, 100, 1 } said = at(500) pass() clock = clock + 10 PLAYER_AT = { 498, 2, 1 } pass() assert(text() == GF.L.ARRIVED, text())
    GF.Travel.Find = function() return function() end end -- still thinking
    PLAYER_AT = { 498, 2, 0 } clock = clock + 0.2 T.Look() assert(text() == GF.L.SEARCHING_WAY, "says to be there on another continent: " .. text())
    PLAYER_AT = { 498, 2, 1 } clock = clock + 0.2 T.Look() RunTimers() assert(text() == GF.L.ARRIVED, text())
    local asked = 0 GF.Router.Find = function(_, _, done) asked = asked + 1 return function() end end
    PLAYER_AT = { 900, 2, 1 } clock = clock + 0.2 T.Look() local once = asked PLAYER_AT = { 1200, 2, 1 } clock = clock + 0.2 T.Look()
    for _, leg in ipairs(T.legs) do assert(not leg.isFromPlayer) end assert(once > 0 and asked > once, "keeps the way of the place left behind") GF.Router.Find = find
    -- a step without a place: at the place of the next one it does not claim to be right
    said = nil T.Refresh() RunTimers() local node = T.OwnGoal() local state, kept = node.step, node.mode node.step, node.mode = step + 1, "walk"
    PLAYER_AT = { node.wx, node.wy, node.instance } clock = clock + 5 T.Look() RunTimers()
    assert(text() == GF.L.NO_PLACE, "there, but for another step: " .. text()) node.step = step assert(text() == GF.L.ARRIVED) node.step, node.mode = state, kept
    -- going away from a step and right back leaves a report, going on does not
    local active = GF.Sources.GetActive GuideFusionRoutes.arrowReports = nil
    local function go(to, seconds) T.NoteLeaving() clock = clock + seconds GF.Sources.GetActive = function() return ref, to end RunTimers() end
    go(step + 1, 3) assert(not GuideFusionRoutes.arrowReports) go(step, 3) local reports = GuideFusionRoutes.arrowReports
    assert(#reports == 1 and table.concat(reports[1].before, "|"):find("way: ", 1, true) and #reports[1].after > 2, "no report")
    clock = clock + 60 go(step + 1, 60) go(step, 60) assert(#reports == 1, "reports a step that took a while")
    for _ = 1, 8 do go(step + 1, 1) go(step, 1) end assert(#reports == 5) GuideFusionRoutes.arrowReports, GF.Sources.GetActive = nil, active
    source.GetAim, GF.Router.Find, GF.Travel.Find, PLAYER_AT = get, find, travel, here T.Refresh() RunTimers()
end

-- to Mount Hyjal: RestedXP does not know its flight points, and the last part may have no way on foot
do
    local source, flights, find, has = GF.Sources.Get("restedxp"), GuideFusionRoutes.flights, GF.Router.Find, GF.Router.HasMap
    GuideFusionRoutes.flights = { points = { [3242] = true, [52] = true }, maps = {} }
    local points, count = {}, {} for _, point in ipairs(source.GetFlights()) do points[point.flight] = point count[point.flight] = (count[point.flight] or 0) + 1 end
    for id, n in pairs(count) do assert(n == 1, "twice: " .. id) end
    local hyjal, everlook = points[3242], points[52]
    assert(hyjal and hyjal.isKnown and hyjal.instance == 1, "no flight to Hyjal")
    if everlook and everlook.isKnown then
        local vain, goal, got = 0, { wx = hyjal.wx - 150, wy = hyjal.wy, instance = 1, mode = "walk", kind = "turnin", step = 1, chapter = 1 }, nil
        GF.Router.HasMap = function() return true end
        GF.Router.Find = function(from, to, done) if to == goal then vain = vain + 1 end done(to ~= goal and { from, to } or nil, 1, GF.Journey.Distance(from, to)) return function() end end
        GF.Travel.Find({ wx = everlook.wx + 40, wy = everlook.wy, instance = 1 }, goal, function(segments) got = segments end)
        local last = got and got[#got] assert(last and last.mode == "walk" and last.points[1].flight == 3242 and last.points[#last.points] == goal, "gives up the whole journey")
        local flies for _, segment in ipairs(got) do flies = flies or segment.mode == "fly" end assert(flies and vain <= 3, vain)
    end
    GF.Router.Find, GF.Router.HasMap, GuideFusionRoutes.flights = find, has, flights
end

print("size, compact view, settings, way ahead, follow, arrow, step window, buttons, far places: ok")

SlashCmdList.GUIDEFUSION(" Install ") assert(GF.Setup.frame:IsShown() and GF.Setup.page == 1) RunTimers()
assert(not GF.Setup.isChecking) for _ = 1, 2 do SlashCmdList.GUIDEFUSION("install check") end assert(GF.Setup.isChecking and GF.Setup.frame.status.bar:IsShown())
RunTimers() assert(not GF.Setup.isChecking and next(GuideFusionDB.dungeons)) GF.Setup.Finish(false)
for _, page in ipairs(GF.Settings.PAGES) do for _, group in ipairs(page.groups) do for _, item in ipairs(group.items) do
    if item.key == "setup" then assert(item.kind == "action") GF.hasSetupButton = true end
end end end
assert(GF.hasSetupButton)
