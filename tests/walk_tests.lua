-- The real window with real guides and GuideFusion's own router.
local source = GF.Sources.Get("restedxp")
local start
for _, ref in ipairs(source.GetGuides()) do
    if ref.group:find("Forever Dungeon Guide") and source.GetNext(ref) then start = ref break end
end
assert(start)
GuideFusion_Toggle()
RunTimers()
local window = GF.MainWindow
window.scopeTabs.buttons.journey:Click()
local clock = PY_CLOCK()
window:Open(start)
RunTimers()
window.frame.scripts.OnUpdate(window.frame, 2)

local journey = window.journey
local found, pathless, straight, walked, points, longest = 0, 0, 0, 0, 0, 0
for i, node in ipairs(journey.nodes) do
    if node.path then
        found = found + 1
        straight = straight + GF.Journey.Distance(journey.nodes[i - 1], node)
        walked = walked + node.path.yards
        points = points + #node.path.points
        longest = math.max(longest, #node.path.points)
        assert(node.path.points[#node.path.points].at == 1)
        assert(GF.Journey.PointAlong(node.path, 0).wx == journey.nodes[i - 1].wx)
    elseif node.isPathless then
        pathless = pathless + 1
        local from = journey.nodes[i - 1]
        print(("  no path: %s %.1f,%.1f -> %s %.1f,%.1f (%d yd)"):format(from.map, from.x * 100, from.y * 100,
            node.map, node.x * 100, node.y * 100, GF.Journey.Distance(from, node)))
    end
end
print(("%d legs with a path, %d without, straight %.0f yd, walked %.0f yd, %d points (longest %d), %.1f s"):format(
    found, pathless, straight, walked, points, longest, (PY_CLOCK() - clock) / 1000))
assert(found > pathless * 5, "too few paths found")
assert(walked > straight)
assert(next(GF.Towns.Of("A")) == nil and not GuideFusionDB.towns, "towns without QuestieDB")

for _, view in ipairs({ "zone", "continent", "world" }) do
    window.viewTabs.buttons[view]:Click()
    local most = 0
    for i = 1, #journey.stations do
        window:SeekToNode(journey.stations[i].first)
        most = math.max(most, window.canvas.drawnCount)
    end
    local t = PY_CLOCK()
    window.canvas:Invalidate()
    window:Render()
    print(("  view %-9s up to %d lines, redraw %.0f ms"):format(window.canvas.view, most, PY_CLOCK() - t))
    assert(most < 4000, "line limit reached")
end
window:Seek(0)
window.playButton:Click()
while window.isPlaying do window.frame.scripts.OnUpdate(window.frame, 0.25) end
print("walking paths: ok")

-- every zone is drawn as explored
local canvas = window.canvas
canvas.artMap = nil
canvas:DrawArt(1429)
local shown = 0
for _, texture in ipairs(canvas.overlays) do if texture.shown then shown = shown + 1 end end
assert(shown >= 12, "Elwynn Forest not revealed")
canvas:DrawArt(1453)
for _, texture in ipairs(canvas.overlays) do assert(not texture.shown, "leftover map part") end
print("explored maps: ok")

for _, node in ipairs(journey.nodes) do
    local title = node.title or ""
    if node.kind == "turnin" then assert(not title:find("^%s*|?T?.*Accept "), title) end
end
-- the look: pins, focus, card, colours of guide texts
window.viewTabs.buttons.zone:Click()
local longestStation = journey.stations[1]
for _, station in ipairs(journey.stations) do
    if station.last - station.first > longestStation.last - longestStation.first then longestStation = station end
end
window:SeekToNode(longestStation.first)
assert(canvas.pinCount > 0, "no pins")
local goal = GF.Journey.GoalAt(journey, longestStation.first, 0)
assert(window.goal == goal and window.card.heading.text == GF.Theme.SignText(journey.nodes[goal]))
for i = 1, canvas.pinCount do canvas.pins[i].scripts.OnEnter(canvas.pins[i]) end
canvas.pins[canvas.pinCount]:Click()
for _, node in ipairs(journey.nodes) do
    assert(not (node.text and node.text:find("RXP_%u+_")), "unresolved colour name")
end
for name in pairs({ zone = 1, continent = 1, world = 1 }) do
    window.viewTabs.buttons[name]:Click()
    assert(window.viewTabs.buttons[name].isSelected and canvas.view == name)
end
print("pins, card, tabs: ok")

-- the tree: every station and every goal of the current one, playback follows
local tree = window.tree
window.viewTabs.buttons.tree:Click()
assert(tree.frame:IsShown() and not canvas.frame:IsShown())
window:Open(window.ref)
RunTimers()
journey = window.journey
assert(tree.frame:IsShown(), "tree gone after loading")
local chapters = #journey.chapters
for i, station in ipairs(journey.stations) do
    window:SeekToNode(station.first)
    local goals = GF.Journey.Goals(journey, station)
    local shownMedals, chapterMedals = 0, 0
    for _, medal in ipairs(tree.medals) do
        if medal.shown then
            shownMedals = shownMedals + 1
            if medal.isChapter and not medal.node then chapterMedals = chapterMedals + 1 end
            medal.scripts.OnEnter(medal)
        end
    end
    assert(shownMedals == #journey.stations + chapterMedals + #goals, "tree incomplete at station " .. i)
    assert(chapterMedals >= 1 and chapterMedals <= chapters)
    for _ = 1, 200 do tree:Animate(0.05) end
    assert(tree.offset == tree.target and tree.offset >= 0)
    assert(tree.offset <= math.max(0, tree.contentHeight - tree.height))
end
tree.frame.scripts.OnMouseWheel(tree.frame, 100)
assert(tree.target == 0)
tree.frame.scripts.OnMouseWheel(tree.frame, -10000)
assert(tree.target == math.max(0, tree.contentHeight - tree.height))
window:Seek(0)
window.playButton:Click()
local t = PY_CLOCK()
local ticks = 0
while window.isPlaying do window.frame.scripts.OnUpdate(window.frame, 0.25) ticks = ticks + 1 end
print(("  tree: %.0f px high, playback %.2f ms per frame"):format(tree.contentHeight, (PY_CLOCK() - t) / ticks))
for i = 1, tree.linkCount do assert((tree.links[i].line.alpha or 1) * tree.links[i].line.color[4] == 1, "link not lit at the end") end
for _, station in ipairs(journey.stations) do
    if station.first == longestStation.first then longestStation = station end
end
window.modeTabs.buttons.stations:Click()
window:SeekToNode(longestStation.first)
local goals = GF.Journey.Goals(journey, longestStation)
assert(window.goalRows[goals[#goals]], "steps missing in the list")
window.list.rows[window.goalRows[goals[2]]].onClick()
assert(window.goal == goals[2] and window.list.rows[window.goalRows[goals[2]]].isSelected)
window.viewTabs.buttons.zone:Click()
assert(not tree.frame:IsShown() and canvas.frame:IsShown())
for _, row in ipairs(window.list.rows) do assert(row.text ~= "" and not row.text:find("|T"), "bad row text") end
print("tree, steps: ok")
