local _, ns = ...

-- Pure logic without any game API, so it can be tested outside the client.
---@class GFJourneyLogic
local Journey = {}
ns.Journey = Journey

-- Playback pacing. This is a readable animation, not a travel time estimate.
local WALK_YARDS_PER_SECOND = 150
local FLY_YARDS_PER_SECOND = 900
local WALK_MIN, WALK_MAX = 0.08, 2.5
local FLY_MIN, FLY_MAX = 0.8, 3
local JUMP_SECONDS = 1
local DUNGEON_PAUSE = 1.5
local UNKNOWN_DISTANCE_SECONDS = 0.5

-- Bends of a walking path smaller than this are not visible on a map.
local PATH_TOLERANCE = 3 -- yards

-- Fewer nodes than this in a neighbouring zone count as a border crossing.
local MIN_ZONE_NODES = 3

---@param value number
---@param low number
---@param high number
---@return number
local function clamp(value, low, high)
    return math.max(low, math.min(high, value))
end

---@param from GFNode
---@param to GFNode
---@return number|nil yards
function Journey.Distance(from, to)
    if not (from.wx and to.wx and from.wy and to.wy) or from.instance ~= to.instance then
        return nil
    end
    local dx, dy = to.wx - from.wx, to.wy - from.wy
    return math.sqrt(dx * dx + dy * dy)
end

---@param from GFNode
---@param to GFNode
---@return number seconds
local function legDuration(from, to)
    local pause = to.kind == "dungeon" and DUNGEON_PAUSE or 0
    if to.mode ~= "walk" and to.mode ~= "fly" then
        return JUMP_SECONDS + pause
    end
    local yards = to.path and to.path.yards or Journey.Distance(from, to)
    if not yards then
        return UNKNOWN_DISTANCE_SECONDS + pause
    end
    if to.mode == "fly" then
        return clamp(yards / FLY_YARDS_PER_SECOND, FLY_MIN, FLY_MAX) + pause
    end
    return clamp(yards / WALK_YARDS_PER_SECOND, WALK_MIN, WALK_MAX) + pause
end

---@param nodes GFNode[]
---@return number[] timeline
---@return number duration
local function buildTimeline(nodes)
    local timeline, time = {}, 0
    for i, node in ipairs(nodes) do
        if i > 1 then
            time = time + legDuration(nodes[i - 1], node)
        end
        timeline[i] = time
    end
    return timeline, time
end

--- Recalculates the playback times after paths were added.
---@param journey GFJourney
function Journey.Retime(journey)
    journey.timeline, journey.duration = buildTimeline(journey.nodes)
end

--- Keeps only the bends that matter (Douglas-Peucker).
---@param points GFPathPoint[]
---@param first number
---@param last number
---@param keep table<number, boolean>
local function markBends(points, first, last, keep)
    local a, b = points[first], points[last]
    local dx, dy = b.wx - a.wx, b.wy - a.wy
    local lengthSquared = dx * dx + dy * dy
    local farthest, farthestDistance = nil, PATH_TOLERANCE * PATH_TOLERANCE
    for i = first + 1, last - 1 do
        local px, py = points[i].wx - a.wx, points[i].wy - a.wy
        local t = lengthSquared > 0 and clamp((px * dx + py * dy) / lengthSquared, 0, 1) or 0
        local ox, oy = px - t * dx, py - t * dy
        local distance = ox * ox + oy * oy
        if distance > farthestDistance then
            farthest, farthestDistance = i, distance
        end
    end
    if farthest then
        keep[farthest] = true
        markBends(points, first, farthest, keep)
        markBends(points, farthest, last, keep)
    end
end

---@param from GFNode
---@param to GFNode
---@param found GFPathPoint[]
---@return GFPath
function Journey.MakePath(from, to, found)
    ---@type GFPathPoint[]
    local all = { { wx = from.wx, wy = from.wy, instance = from.instance } }
    for _, point in ipairs(found) do
        all[#all + 1] = point
    end
    all[#all + 1] = { wx = to.wx, wy = to.wy, instance = to.instance }

    ---@type table<number, boolean>
    local keep = { [1] = true, [#all] = true }
    markBends(all, 1, #all, keep)
    ---@type GFPathPoint[]
    local points = {}
    local yards = 0
    for i, point in ipairs(all) do
        if keep[i] then
            local previous = points[#points]
            if previous then
                yards = yards + math.sqrt((point.wx - previous.wx) ^ 2 + (point.wy - previous.wy) ^ 2)
            end
            points[#points + 1] = { wx = point.wx, wy = point.wy, instance = point.instance, at = yards }
        end
    end
    for _, point in ipairs(points) do
        point.at = yards > 0 and point.at / yards or 0
    end
    return { points = points, yards = yards }
end

---@param path GFPath
---@param fraction number
---@return GFPathPoint
function Journey.PointAlong(path, fraction)
    local points = path.points
    for i = 2, #points do
        local a, b = points[i - 1], points[i]
        if fraction <= b.at then
            local t = b.at > a.at and (fraction - a.at) / (b.at - a.at) or 0
            return { wx = a.wx + (b.wx - a.wx) * t, wy = a.wy + (b.wy - a.wy) * t, instance = a.instance }
        end
    end
    return points[#points]
end

---@param nodes GFNode[]
---@param mapName fun(map: number): string
---@return GFStation[]
local function buildStations(nodes, mapName)
    ---@type GFStation[]
    local raw = {}
    for i, node in ipairs(nodes) do
        local current = raw[#raw]
        if node.kind == "dungeon" then
            raw[#raw + 1] = {
                kind = "dungeon", title = node.dungeon or mapName(node.map),
                chapter = node.chapter, map = node.map, first = i, last = i,
            }
        elseif current and current.kind == "zone" and current.map == node.map
            and current.chapter == node.chapter then
            current.last = i
        else
            raw[#raw + 1] = {
                kind = "zone", title = mapName(node.map),
                chapter = node.chapter, map = node.map, first = i, last = i,
            }
        end
    end

    -- Fold short detours (A, 1 node in B, A) back into the surrounding zone.
    ---@type GFStation[]
    local stations = {}
    local i = 1
    while i <= #raw do
        local station, previous, following = raw[i], stations[#stations], raw[i + 1]
        local isDetour = station.kind == "zone" and previous and following
            and previous.kind == "zone" and following.kind == "zone"
            and previous.map == following.map
            and previous.chapter == station.chapter and following.chapter == station.chapter
            and station.last - station.first + 1 < MIN_ZONE_NODES
        if isDetour then
            previous.last = following.last
            i = i + 2
        else
            stations[#stations + 1] = station
            i = i + 1
        end
    end
    return stations
end

---@param chapters GFChapter[]
---@param mapName fun(map: number): string
---@return GFJourney
function Journey.Build(chapters, mapName)
    ---@type GFNode[]
    local nodes = {}
    for chapterIndex, chapter in ipairs(chapters) do
        for _, node in ipairs(chapter.nodes) do
            node.chapter = chapterIndex
            local previous = nodes[#nodes]
            -- Changing continents on foot is impossible: boat, zeppelin or portal.
            if previous and node.mode == "walk" and node.instance and previous.instance
                and node.instance ~= previous.instance then
                node.mode = "ship"
            end
            nodes[#nodes + 1] = node
        end
    end
    local timeline, duration = buildTimeline(nodes)
    return {
        chapters = chapters,
        nodes = nodes,
        timeline = timeline,
        duration = duration,
        stations = buildStations(nodes, mapName),
    }
end

--- Finds the leg played at a given time.
---@param journey GFJourney
---@param time number
---@return number index      last node already reached
---@return number fraction   progress towards the next node, 0..1
function Journey.Locate(journey, time)
    local timeline = journey.timeline
    local count = #timeline
    if count == 0 then
        return 0, 0
    end
    if time >= journey.duration then
        return count, 0
    end
    local low, high = 1, count
    while low < high do
        local middle = math.ceil((low + high) / 2)
        if timeline[middle] <= time then
            low = middle
        else
            high = middle - 1
        end
    end
    local span = (timeline[low + 1] or timeline[low]) - timeline[low]
    if span <= 0 then
        return low, 0
    end
    return low, clamp((time - timeline[low]) / span, 0, 1)
end

---@param journey GFJourney
---@param nodeIndex number
---@return number|nil stationIndex
function Journey.StationAt(journey, nodeIndex)
    for i, station in ipairs(journey.stations) do
        if nodeIndex >= station.first and nodeIndex <= station.last then
            return i
        end
    end
    return nil
end

--- First node at or after a step of a chapter.
---@param journey GFJourney
---@param chapter number
---@param step number
---@return number|nil nodeIndex
function Journey.NodeForStep(journey, chapter, step)
    for i, node in ipairs(journey.nodes) do
        if node.chapter == chapter and node.step >= step then
            return i
        end
    end
    return nil
end

--- The next node where something is to be done.
---@param journey GFJourney
---@param index number
---@param fraction number
---@return number|nil index
function Journey.GoalAt(journey, index, fraction)
    for i = fraction > 0 and index + 1 or index, #journey.nodes do
        if journey.nodes[i].kind ~= "path" then
            return i
        end
    end
    return nil
end

--- Nodes of a station where something is to be done.
---@param journey GFJourney
---@param station GFStation
---@return number[] indexes
function Journey.Goals(journey, station)
    local goals = {}
    for index = station.first, station.last do
        if journey.nodes[index].kind ~= "path" then
            goals[#goals + 1] = index
        end
    end
    return goals
end
