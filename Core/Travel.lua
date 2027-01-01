local _, ns = ...

local Journey, Router, Shape, Sources = ns.Journey, ns.Router, ns.Shape, ns.Sources

-- The fastest way to a far place: on foot to a flight master, dock or portal, and on from
-- there. Planned with estimated walking times first. Every walk the plan relies on is then
-- searched for real, and the plan is made again if one turns out longer than expected.
---@class GFTravel
local Travel = {}
ns.Travel = Travel

---@class GFTravelSegment
---@field mode GFTravelMode
---@field points GFPathPoint[]
---@field board GFNode|nil  where a flight or ship starts

---@class GFHub: GFPathPoint
---@field name string|nil
---@field flight number|nil  id of the flight point

---@class GFLink
---@field from number      places in the list of hubs
---@field to number
---@field seconds number
---@field course GFPathPoint[]|nil
---@field mode GFTravelMode

local RUN_SPEED = 7
-- Paths are about this much longer than the straight line.
local DETOUR = 1.25
local FLIGHT_SECONDS = 20 -- to talk to the flight master and get going
local MAX_SEARCHES = 12
local STRAIGHT_YARDS = 15
-- No way on foot is known for the last part, for example up a mountain. It is drawn straight then, because the journey up
-- to there is right all the same. Any other way that is not much longer is better.
local UNKNOWN_FACTOR, UNKNOWN_SECONDS = 3, 300
-- After so many vain searches from different sides the goal cannot be walked to. Every further one would take just as long.
local MAX_VAIN = 2
-- A guide that says "fly to X" is right, unless the flight point is certainly missing.
local GOAL_FLIGHT_YARDS = 200
local START, GOAL = 1, 2

---@type table<string, { seconds: number, points: GFPathPoint[]|nil }>
local walks = {}

---@param from GFPathPoint
---@param to GFPathPoint
---@return string
local function keyOf(from, to)
    return ("%s:%d:%.0f:%.0f:%.0f:%.0f"):format(ns.Settings.Get("wayStyle"), from.instance, from.wx, from.wy, to.wx, to.wy)
end

---@param player GFPathPoint
---@param goal GFNode
---@return GFHub[]
---@return table<number, GFLink[]> links  by the hub they start at
local function collect(player, goal)
    ---@type GFHub[]
    local hubs = { player, goal }
    ---@type table<number, GFLink[]>
    local links = {}
    ---@param link GFLink
    local function add(link)
        links[link.from] = links[link.from] or {}
        table.insert(links[link.from], link)
    end
    for _, source in ipairs(Sources.Available()) do
        local first = #hubs + 1
        for _, point in ipairs(source.GetFlights()) do
            local yards = goal.mode == "fly" and Journey.Distance(point, goal)
            if point.isKnown or not point.isMissing and yards and yards < GOAL_FLIGHT_YARDS then
                hubs[#hubs + 1] = point
            end
        end
        local last = #hubs
        for from = first, last do
            for to = first, last do
                local seconds = from ~= to and source.FlightSeconds(hubs[from].flight, hubs[to].flight)
                if seconds then
                    add({ from = from, to = to, seconds = seconds + FLIGHT_SECONDS, mode = "fly" })
                end
            end
        end
    end
    local side = UnitFactionGroup("player") == "Horde" and "H" or "A"
    for _, line in ipairs(ns.Transports) do
        if not line.side or line.side == side then
            local course = line.course
            hubs[#hubs + 1] = course[1]
            hubs[#hubs + 1] = {
                wx = course[#course].wx, wy = course[#course].wy, instance = course[#course].instance,
                name = ns.Geo.MapName(line.map),
            }
            add({ from = #hubs - 1, to = #hubs, seconds = line.wait + line.ride, mode = "ship", course = course })
        end
    end
    return hubs, links
end

--- Fastest chain of links from start to goal (Dijkstra; there are fewer than 100 hubs).
---@param hubs GFHub[]
---@param links table<number, GFLink[]>
---@param known table<number, table<number, number>>  searched walks in seconds
---@return GFLink[]|nil
local function plan(hubs, links, known)
    ---@type table<number, number>, table<number, GFLink>, table<number, boolean>
    local best, via, isDone = { [START] = 0 }, {}, {}
    while true do
        local here, seconds = nil, math.huge
        for i, value in pairs(best) do
            if not isDone[i] and value < seconds then
                here, seconds = i, value
            end
        end
        if not here then
            return nil
        elseif here == GOAL then
            break
        end
        isDone[here] = true
        ---@param to number
        ---@param cost number
        ---@param link GFLink|nil
        local function reach(to, cost, link)
            if not isDone[to] and seconds + cost < (best[to] or math.huge) then
                best[to] = seconds + cost
                via[to] = link or { from = here, to = to, seconds = cost, mode = "walk" }
            end
        end
        local searched = known[here]
        for to, hub in ipairs(hubs) do
            local yards = to ~= here and Journey.Distance(hubs[here], hub)
            if yards then
                reach(to, searched and searched[to] or yards * DETOUR / RUN_SPEED)
            end
        end
        for _, link in ipairs(links[here] or {}) do
            reach(link.to, link.seconds, link)
        end
    end
    ---@type GFLink[]
    local chain = {}
    local at = GOAL
    while at ~= START do
        table.insert(chain, 1, via[at])
        at = via[at].from
    end
    return chain
end

---@param mode GFTravelMode
---@param from GFPathPoint
---@param name string|nil
---@param goal GFNode
---@return GFNode
function Travel.NewBoard(mode, from, name, goal)
    return {
        wx = from.wx, wy = from.wy, instance = from.instance, mode = mode, kind = "travel",
        step = goal.step, chapter = goal.chapter,
        title = (mode == "fly" and ns.L.TAKE_FLIGHT or ns.L.TAKE_SHIP):format(name or "?"),
    }
end

---@param hubs GFHub[]
---@param chain GFLink[]
---@param paths table<number, table<number, GFPathPoint[]>>
---@return GFTravelSegment[]
local function build(hubs, chain, paths)
    local goal = hubs[GOAL] --[[@as GFNode]]
    ---@type GFTravelSegment[]
    local segments = {}
    local i = 1
    while chain[i] do
        local link = chain[i]
        local from, to = hubs[link.from], hubs[link.to]
        if link.mode == "walk" then
            segments[#segments + 1] = { mode = "walk", points = paths[link.from][link.to] }
        elseif link.mode == "fly" then
            -- One order at the flight master, whatever it passes on the way.
            while chain[i + 1] and chain[i + 1].mode == "fly" do
                i = i + 1
                to = hubs[chain[i].to]
            end
            segments[#segments + 1] = {
                mode = "fly", points = ns.Flights.Course(from.flight, to.flight) or Shape.Bow(from, to),
                board = Travel.NewBoard("fly", from, to.name, goal),
            }
            segments[#segments].board.flight, segments[#segments].board.from = to.flight, from.name
        else
            segments[#segments + 1] = {
                mode = "ship", points = link.course, board = Travel.NewBoard("ship", from, to.name, goal),
            }
        end
        i = i + 1
    end
    return segments
end

--- Searches the fastest way; the callback may run inside this call.
---@param player GFPathPoint
---@param goal GFNode
---@param onDone fun(segments: GFTravelSegment[]|nil)
---@return fun() cancel
function Travel.Find(player, goal, onDone)
    local hubs, links = collect(player, goal)
    ---@type table<number, table<number, number>>, table<number, table<number, GFPathPoint[]>>
    local known, paths = {}, {}
    local searches, vain, isCancelled = 0, 0, false
    ---@type fun()|nil
    local cancelSearch

    ---@param link GFLink
    ---@param seconds number
    ---@param points GFPathPoint[]|nil
    local function learn(link, seconds, points)
        known[link.from], paths[link.from] = known[link.from] or {}, paths[link.from] or {}
        known[link.from][link.to], paths[link.from][link.to] = seconds, points
    end

    ---@param link GFLink
    local function learnUnknown(link)
        learn(link, link.seconds * UNKNOWN_FACTOR + UNKNOWN_SECONDS, { hubs[link.from], hubs[link.to] })
    end

    local function advance()
        while true do
            local chain = plan(hubs, links, known)
            ---@type GFLink|nil
            local open
            for _, link in ipairs(chain or {}) do
                if link.mode == "walk" and not (known[link.from] and known[link.from][link.to]) then
                    open = link
                    break
                end
            end
            if not chain or not open then
                onDone(chain and build(hubs, chain, paths) or nil)
                return
            end
            local from, to = hubs[open.from], hubs[open.to]
            local key = keyOf(from, to)
            local walk = walks[key]
            if walk then
                learn(open, walk.seconds, walk.points)
            elseif Journey.Distance(from, to) < STRAIGHT_YARDS then
                learn(open, open.seconds, { from, to })
            elseif not Router.HasMap(from.instance) then
                learn(open, math.huge, nil)
            elseif open.from ~= START and (searches >= MAX_SEARCHES or open.to == GOAL and vain >= MAX_VAIN) then
                learnUnknown(open)
            elseif searches >= MAX_SEARCHES then
                onDone(nil)
                return
            else
                searches = searches + 1
                cancelSearch = Router.Find(from --[[@as GFNode]], to --[[@as GFNode]], function(points, _, yards)
                    if isCancelled then
                        return
                    end
                    local path = points and Journey.MakePath(from --[[@as GFNode]], to --[[@as GFNode]], points)
                    local seconds = path and math.max(yards, path.yards) / RUN_SPEED or math.huge
                    if not path and open.to == GOAL and open.from ~= START then
                        vain = vain + 1
                        learnUnknown(open)
                        advance()
                        return
                    end
                    -- Ways from the character are never asked for twice.
                    if open.from ~= START then
                        walks[key] = { seconds = seconds, points = path and path.points }
                    end
                    learn(open, seconds, path and path.points)
                    advance()
                end)
                return
            end
        end
    end
    advance()
    return function()
        isCancelled = true
        if cancelSearch then
            cancelSearch()
        end
    end
end
