local Journey = GF.Journey
local function node(map, wx, wy, extra)
    local n = { map = map, x = 0, y = 0, wx = wx, wy = wy, instance = 1, mode = "walk", kind = "path", step = 1, chapter = 1 }
    for k, v in pairs(extra or {}) do n[k] = v end
    return n
end
local function build(...)
    local chapters = {}
    for i, nodes in ipairs({ ... }) do chapters[i] = { name = "C" .. i, nodes = nodes, skippedDungeons = {} } end
    return Journey.Build(chapters, function(map) return "Zone " .. map end)
end

-- empty journeys must not break playback
local empty = build({})
assert(empty.duration == 0 and Journey.Locate(empty, 0) == 0)

-- timeline and interpolation: 150 yards on foot take one second
local line = build({ node(1, 0, 0), node(1, 150, 0), node(1, 300, 0) })
assert(line.duration == 2)
local index, fraction = Journey.Locate(line, 1.5)
assert(index == 2 and math.abs(fraction - 0.5) < 1e-9)
assert(Journey.Locate(line, 0) == 1 and Journey.Locate(line, 2) == 3 and Journey.Locate(line, 99) == 3)

-- continent change without flight or hearthstone is a ship
local ship = build({ node(1, 0, 0), node(2, 0, 0, { instance = 0 }) })
assert(ship.nodes[2].mode == "ship")
local hearth = build({ node(1, 0, 0), node(2, 0, 0, { instance = 0, mode = "hearth" }) })
assert(hearth.nodes[2].mode == "hearth")

-- short detours fold into the zone around them, dungeons always stay visible
local detour = build({ node(1, 0, 0), node(1, 1, 0), node(2, 2, 0), node(1, 3, 0) })
assert(#detour.stations == 1 and detour.stations[1].last == 4)
local dungeon = build({ node(1, 0, 0), node(1, 1, 0, { kind = "dungeon", dungeon = "RFC" }), node(1, 2, 0) })
assert(#dungeon.stations == 3 and dungeon.stations[2].title == "RFC")

-- stations cover every node, and chapters never share one
local two = build({ node(1, 0, 0), node(1, 1, 0) }, { node(1, 2, 0) })
assert(#two.stations == 2 and two.nodes[3].chapter == 2)
for i = 1, 3 do assert(Journey.StationAt(two, i)) end
two.nodes[3].step = 7
assert(Journey.NodeForStep(two, 2, 5) == 3 and Journey.NodeForStep(two, 2, 8) == nil)
