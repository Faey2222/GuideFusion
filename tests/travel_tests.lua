-- The fastest way to far places, with the real maps, flight times and ship courses.
local Travel, Journey = GF.Travel, GF.Journey
local source = GF.Sources.Get("restedxp")
GuideFusionDB = {}
local isHorde = PLAYER.faction == "Horde"
local flights = {}
for _, point in ipairs(source.GetFlights()) do flights[point.flight] = point end
assert(next(flights), "no flight points")
-- flight points lie in the zones they are named after
local check = isHorde and { 25, 1413, "Crossroads" } or { 4, 1436, "Westfall" }
local x, y = GF.Geo.Project(flights[check[1]], check[2])
assert(flights[check[1]].name:find(check[3]) and x > 0.3 and x < 0.7 and y > 0.2 and y < 0.7, x .. " " .. y)

local function place(map, px, py, mode) local n = GF.Geo.NewTarget(map, px / 100, py / 100, "goal") n.mode = mode or "walk" return n end
local slowest = 0
local function find(title, from, to)
    local clock, result = PY_CLOCK(), nil
    Travel.Find({ wx = from.wx, wy = from.wy, instance = from.instance }, to, function(segments) result = segments or false end)
    RunTimers()
    assert(result ~= nil, "no answer")
    local text = {}
    for i, s in ipairs(result or {}) do
        text[i] = s.mode .. (s.board and " (" .. s.board.title .. ")" or (" %.0f yd"):format((function() local n = 0 for j = 2, #s.points do n = n + Journey.Distance(s.points[j - 1], s.points[j]) end return n end)()))
        assert(#s.points >= 2)
        if s.mode == "walk" and i > 1 then assert(s.points[1].instance == result[i - 1].points[#result[i - 1].points].instance) end
    end
    local ms = PY_CLOCK() - clock slowest = math.max(slowest, ms)
    print(("  %-34s %4.1f s  %s"):format(title, ms / 1000, table.concat(text, " > ")))
    return result
end
local function has(route, mode) for _, s in ipairs(route or {}) do if s.mode == mode then return true end end return false end
RXPCData.flightPaths = {}
do -- roads: more of the way on them, never much longer, and the time is that of the real way
    local SYMBOLS = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
    local function measure(from, to, style)
        GF.Settings.Set("wayStyle", style)
        local points, yards, clock = nil, 0, PY_CLOCK()
        GF.Router.Find(from, to, function(p, _, y) points, yards = p, y end) RunTimers() assert(points, "no way")
        local map, on, all, length = GF.Maps[from.instance], 0, 0, 0
        for i = 2, #points do
            local a, b = points[i - 1], points[i] local far = Journey.Distance(a, b) length = length + far
            for t = 0, 1, 4 / math.max(4, far) do
                local gx = math.floor((a.wy + (b.wy - a.wy) * t - map.x0) / (1600 / 3 / 67)) local gy = math.floor((a.wx + (b.wx - a.wx) * t - map.y0) / (1600 / 3 / 67))
                local text, cell, at = GF.Roads[from.instance][math.floor(gx / 67) * map.ny + math.floor(gy / 67)] or "", (gx % 67) * 67 + gy % 67, 0
                all = all + 1
                for s = 1, #text, 3 do
                    at = at + (SYMBOLS:find(text:sub(s, s), 1, true) - 1) * 64 + SYMBOLS:find(text:sub(s + 1, s + 1), 1, true) - 1
                    if cell < at then on = on + (text:sub(s + 2, s + 2) ~= "A" and 1 or 0) break end
                end
            end
        end
        return on / all, length, yards, PY_CLOCK() - clock, #points
    end
    local ways = isHorde and { { "Razor Hill - Crossroads", 1411, 52, 42, 1413, 52, 30 }, { "Crossroads - Camp Taurajo", 1413, 52, 30, 1413, 45, 59 }, { "Brill - Undercity", 1420, 61, 52, 1420, 62, 66 } }
        or { { "Goldshire - Sentinel Hill", 1429, 42, 65, 1436, 56, 47 }, { "Goldshire - Lakeshire", 1429, 42, 65, 1433, 27, 45 }, { "Auberdine - Ashenvale", 1439, 37, 44, 1440, 27, 25 } }
    for _, w in ipairs(ways) do
        local a, b = place(w[2], w[3], w[4]), place(w[5], w[6], w[7])
        local fastShare, fastYards, _, fastTime, n1 = measure(a, b, "fast")
        local share, length, yards, time, n2 = measure(a, b, "roads")
        print(("  %-26s fast %5.0f yd, %3.0f %% road, %d points, %.1f s | roads %5.0f yd, %3.0f %% road, %d points, %.1f s"):format(w[1], fastYards, fastShare * 100, n1, fastTime / 1000, length, share * 100, n2, time / 1000))
        assert(share > fastShare and share > 0.8 and length < fastYards * 1.4 and yards > length * 0.9 and yards < length * 1.35, "roads are not followed")
    end
    -- another choice opens what was found before
    local a, b = place(ways[1][2], ways[1][3], ways[1][4]), place(ways[1][5], ways[1][6], ways[1][7])
    local journey = { nodes = { a, b } }
    local function walk(style) GF.Settings.Set("wayStyle", style) GF.Walks.Forget(journey) GF.Walks.Route(journey, function() return 1 end, function() end) RunTimers() return b.path.yards end
    local fast, roads = walk("fast"), walk("roads") assert(roads > fast and walk("fast") == fast, "keeps the old way")
    GF.Settings.Set("wayStyle", "roads")
end
do -- towns come from the installed QuestieDB and are kept until it changes
    local side = isHorde and "A" or "H"
    local stored = GuideFusionDB.towns[side]
    assert(stored.places == GF.Towns.Of(side) and stored.places[0] and stored.places[1] and stored.version:find(":%d"), "towns are not kept")
    assert(not GuideFusionDB.towns[isHorde and "H" or "A"], "own towns are of no use")
end
do -- the shortest way in Ashenvale leads through Astranaar, which is only good for one side
    local west, town, east = place(1440, 32, 48), place(1440, 36, 50), place(1440, 41, 53)
    local function closest(route)
        local best = math.huge
        for _, s in ipairs(route) do for i = 2, #s.points do
            local a, b = s.points[i - 1], s.points[i]
            for t = 0, 1, 0.05 do best = math.min(best, math.sqrt((a.wx + (b.wx - a.wx) * t - town.wx) ^ 2 + (a.wy + (b.wy - a.wy) * t - town.wy) ^ 2)) end
        end end
        return best
    end
    local yards = closest(find("Ashenvale, west to east", west, east))
    print(("  %.0f yd from Astranaar"):format(yards)) assert(isHorde == (yards > 100), "wrong way past the town")
    assert(closest(find("into the town", west, town)) < 10)
    assert(find("out of the town", town, east))
end
if isHorde then
    local razorHill, crossroads, brill, camp = place(1411, 52, 42), place(1413, 52, 30), place(1420, 61, 52), place(1413, 45, 59)
    local walk = find("Razor Hill - Crossroads, no flights", razorHill, crossroads)
    assert(#walk == 1 and walk[1].mode == "walk")
    assert(has(find("Razor Hill - Brill", razorHill, brill), "ship"))
    find("Crossroads - Brill", crossroads, brill)
    find("Crossroads - Booty Bay", crossroads, place(1434, 27, 77))
    find("Thunder Bluff - Razor Hill", place(1456, 45, 60), razorHill)
    RXPCData.flightPaths = { [23] = "Orgrimmar", [25] = "Crossroads", [22] = "Thunder Bluff", [77] = "Camp Taurajo" }
    local ride = find("Orgrimmar - Camp Taurajo, flights", place(1454, 45, 63), camp)
    assert(has(ride, "fly") and ride[2].board.title:find("Camp Taurajo"))
    assert(has(find("Camp Taurajo - Brill, flights", camp, brill), "ship"))
    find("guide: fly to Ratchet", crossroads, place(1413, 63, 37, "fly"))
else
    local goldshire, auberdine = place(1429, 42, 65), place(1439, 37, 44)
    assert(has(find("Goldshire - Auberdine", goldshire, auberdine), "ship"))
    find("Goldshire - Kharanos", goldshire, place(1426, 47, 52))
    find("Dolanaar - Auberdine", place(1438, 56, 58), auberdine)
    find("Goldshire - Sentinel Hill", goldshire, place(1436, 56, 47))
    find("Auberdine - Lakeshire", auberdine, place(1433, 27, 45))
    RXPCData.flightPaths = { [2] = "Stormwind", [4] = "Sentinel Hill", [5] = "Lakeshire", [6] = "Ironforge" }
    assert(has(find("Sentinel Hill - Lakeshire, flights", place(1436, 56, 47), place(1433, 27, 45)), "fly"))
    find("Auberdine - Lakeshire, flights", auberdine, place(1433, 27, 45))
end
print(("travel: ok, slowest %.1f s"):format(slowest / 1000))
