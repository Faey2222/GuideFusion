local _, ns = ...

-- The courses flight masters really fly, and the flight the character is on right now.
---@class GFFlights
local Flights = {}
ns.Flights = Flights

---@class GFFlight
---@field points GFPathPoint[]
---@field name string  where it goes
---@field yards number
---@field from number  when it began

---@class GFFlightEdge
---@field points GFPathPoint[]
---@field yards number

-- Yards per second. The times known for 273 flights are all within three percent of this.
local SPEED = 29.6
-- Until the character sits on the animal.
local TAKE_OFF_SECONDS = 5

---@type table<string, GFFlightEdge>
local edges = {}
---@type table<number, number[]>|nil  flight point -> those with a direct flight
local neighbours
---@type table<string, GFPathPoint[]|false>
local courses = {}

---@param from number
---@param to number
---@return GFFlightEdge|nil
local function edgeOf(from, to)
    local key = from .. "-" .. to
    local text = ns.FlightCourses[key]
    if not edges[key] and text then
        local instance, rest = text:match("^(%d+):(.*)$")
        ---@type GFPathPoint[]
        local points = {}
        local yards = 0
        for wx, wy in rest:gmatch("(%-?%d+),(%-?%d+)") do
            local point = { wx = tonumber(wx), wy = tonumber(wy), instance = tonumber(instance) }
            local last = points[#points]
            yards = yards + (last and ns.Journey.Distance(last, point) or 0)
            points[#points + 1] = point
        end
        edges[key] = { points = points, yards = yards }
    end
    return edges[key]
end

---@param from number
---@return number[]
local function neighboursOf(from)
    if not neighbours then
        neighbours = {}
        for key in pairs(ns.FlightCourses) do
            local a, b = key:match("^(%d+)%-(%d+)$")
            local start = tonumber(a) --[[@as number]]
            neighbours[start] = neighbours[start] or {}
            table.insert(neighbours[start], tonumber(b))
        end
    end
    return neighbours[from] or {}
end

--- Shortest chain of direct flights (Dijkstra).
---@param from number
---@param to number
---@param isKnown table<number, boolean>  places it may pass
---@return number[]|nil ids
local function chain(from, to, isKnown)
    ---@type table<number, number>, table<number, number>, table<number, boolean>
    local best, via, isDone = { [from] = 0 }, {}, {}
    while true do
        local here, yards = nil, math.huge
        for id, value in pairs(best) do
            if not isDone[id] and value < yards then
                here, yards = id, value
            end
        end
        if not here then
            return nil
        elseif here == to then
            break
        end
        isDone[here] = true
        for _, id in ipairs(neighboursOf(here)) do
            local edge = (id == to or isKnown[id]) and edgeOf(here, id)
            if edge and yards + edge.yards < (best[id] or math.huge) then
                best[id], via[id] = yards + edge.yards, here
            end
        end
    end
    local ids = { to }
    while ids[1] ~= from do
        table.insert(ids, 1, via[ids[1]])
    end
    return ids
end

---@type table<number, { count: number, yards: table<number, number> }>
local reach = {}

--- Duration of a flight over the points the character knows. Searched once for each start.
---@param from number
---@param to number
---@return number|nil
function Flights.Seconds(from, to)
    local points, count = Flights.Known()
    if not reach[from] or reach[from].count ~= count then
        ---@type table<number, number>, table<number, boolean>
        local best, isDone = { [from] = 0 }, {}
        while true do
            local here, yards = nil, math.huge
            for id, value in pairs(best) do
                if not isDone[id] and value < yards then
                    here, yards = id, value
                end
            end
            if not here then
                break
            end
            isDone[here] = true
            -- Others are not passed on the way, but the last stop may be one of them.
            for _, id in ipairs((here == from or points[here]) and neighboursOf(here) or {}) do
                local edge = edgeOf(here, id)
                if edge and yards + edge.yards < (best[id] or math.huge) then
                    best[id] = yards + edge.yards
                end
            end
        end
        reach[from] = { count = count, yards = best }
    end
    local yards = reach[from].yards[to]
    return yards and yards / SPEED or nil
end

--- The course over the given flight points, each reached directly from the one before.
---@param ids number[]
---@return GFPathPoint[]|nil
local function join(ids)
    ---@type GFPathPoint[]
    local points = {}
    for i = 2, #ids do
        local edge = edgeOf(ids[i - 1], ids[i])
        if not edge then
            return nil
        end
        for _, point in ipairs(edge.points) do
            points[#points + 1] = point
        end
    end
    return #points > 1 and points or nil
end

---@return table<number, boolean>
local function knownPoints()
    ---@type table<number, boolean>
    local known = {}
    for _, source in ipairs(ns.Sources.Available()) do
        for _, point in ipairs(source.GetFlights()) do
            known[point.flight] = point.isKnown or nil
        end
    end
    return known
end

--- Whether the character can fly to a flight point.
---@param id any
---@return boolean
function Flights.IsKnown(id)
    return knownPoints()[id] == true
end

--- The course between two flight points, over others if there is no direct flight.
---@param from number
---@param to number
---@return GFPathPoint[]|nil
function Flights.Course(from, to)
    if edgeOf(from, to) then
        return edgeOf(from, to).points
    end
    local known = knownPoints()
    local count = 0
    for _ in pairs(known) do
        count = count + 1
    end
    -- With every discovery there may be a shorter way.
    local key = ("%d-%d-%d"):format(from, to, count)
    if courses[key] == nil then
        local ids = chain(from, to, known)
        courses[key] = ids and join(ids) or false
    end
    return courses[key] or nil
end

--- Flight points of this character that GuideFusion has seen itself.
---@return { points: table<number, boolean>, maps: table<number, boolean> }
local function seen()
    GuideFusionRoutes = GuideFusionRoutes or {}
    GuideFusionRoutes.flights = GuideFusionRoutes.flights or { points = {}, maps = {} }
    return GuideFusionRoutes.flights
end

---@param id number
---@return boolean
function Flights.HasSeen(id)
    return seen().points[id] == true
end

--- Whether a flight map of this continent was open, so that all points on it are known.
---@param instance number
---@return boolean
function Flights.HasSeenMap(instance)
    return seen().maps[instance] == true
end

--- All flight points GuideFusion has seen itself, with their number.
---@return table<number, boolean>
---@return number
function Flights.Known()
    local points, count = seen().points, 0
    for _ in pairs(points) do
        count = count + 1
    end
    return points, count
end

--- In the language of the game, once it was on a flight map.
---@param id number
---@return string|nil
function Flights.NameOf(id)
    return seen().names and seen().names[id]
end

local DISCOVER_YARDS = 60

--- The game says that there is a new flight point: it is the one of the nearest flight master.
function Flights.Discover()
    local player = ns.Trip.PlayerPoint()
    for _, source in ipairs(player and ns.Sources.Available() or {}) do
        for _, point in ipairs(source.GetFlights()) do
            local yards = ns.Journey.Distance(player, point)
            if yards and yards < DISCOVER_YARDS then
                seen().points[point.flight] = true
            end
        end
    end
    ns.Trip.Refresh()
end

---@type { name: string, flight: number, Finish: fun() }|nil
local detour

--- Where to walk to because the guide wants to fly there and the character cannot. The line
--- of the guide is ticked off as soon as the character has the flight point.
---@return GFFlightPoint|nil
function Flights.Detour()
    local ref = ns.Sources.GetActive()
    local source = ref and ns.Sources.Get(ref.sourceId)
    local place, Finish = nil, nil
    if source and source.GetDetour then
        place, Finish = source.GetDetour()
    end
    if detour and not place then
        for _, point in ipairs(source and source.GetFlights() or {}) do
            local player = point.flight == detour.flight and point.isKnown and ns.Trip.PlayerPoint()
            local yards = player and ns.Journey.Distance(player, point)
            if yards and yards < DISCOVER_YARDS then
                detour.Finish()
            end
        end
    end
    detour = place and Finish and { name = place.name, flight = place.flight, Finish = Finish } or nil
    return place
end

---@type GFFlight|nil
local current
-- What the open flight map shows.
---@type table<number, { id: number, name: string, isOpen: boolean }>, number|nil
local slots, here = {}, nil

local function readFlightMap()
    local map = C_Map.GetBestMapForUnit("player")
    local nodes = map and C_TaxiMap and C_TaxiMap.GetAllTaxiNodes(map)
    slots, here = {}, nil
    for _, node in ipairs(nodes or {}) do
        slots[node.slotIndex] = {
            id = node.nodeID, name = ns.Plain(node.name),
            isOpen = not Enum.FlightPathState or node.state ~= Enum.FlightPathState.Unreachable,
        }
        seen().names = seen().names or {}
        seen().names[node.nodeID] = ns.Plain(node.name)
        if Enum.FlightPathState and node.state ~= Enum.FlightPathState.Unreachable then
            seen().points[node.nodeID] = true
        end
        if Enum.FlightPathState and node.state == Enum.FlightPathState.Current then
            here = node.nodeID
        end
    end
    local player = here and ns.Trip.PlayerPoint()
    if player then
        seen().maps[player.instance] = true
        ns.Trip.Refresh()
    end
end

--- Where the open flight map has a flight point the character can fly to from here.
---@param id number
---@return number|nil slot
---@return string|nil name
function Flights.SlotOf(id)
    for slot, node in pairs(slots) do
        if node.id == id and node.id ~= here and node.isOpen then
            return slot, node.name
        end
    end
    return nil, nil
end

---@param slot number
local function onTakeOff(slot)
    current = nil
    local goal = slots[slot]
    if not (goal and here) then
        return
    end
    local ids = { here }
    for leg = 1, GetNumRoutes and TaxiGetNodeSlot and GetNumRoutes(slot) or 0 do
        local stop = slots[TaxiGetNodeSlot(slot, leg, false)]
        ids[#ids + 1] = stop and stop.id
    end
    local points = ids[#ids] == goal.id and join(ids) or Flights.Course(here, goal.id)
    if not points then
        return
    end
    local yards = 0
    for i = 2, #points do
        yards = yards + (ns.Journey.Distance(points[i - 1], points[i]) or 0)
    end
    current = { points = points, name = goal.name, yards = yards, from = GetTime() }
end

--- Time left of the flight, for every one the course is known of.
---@return GFTimer|nil
function Flights.Timer()
    if not current then
        return nil
    elseif not ns.Plain(UnitOnTaxi("player")) and GetTime() - current.from > TAKE_OFF_SECONDS then
        current = nil -- landed
        return nil
    end
    local till = current.from + current.yards / SPEED
    return till > GetTime() and { text = current.name, from = current.from, till = till } or nil
end

--- The flight the character took last. Only means something while it is in the air.
---@return GFFlight|nil
function Flights.Current()
    return current
end

function Flights.Create()
    if not TakeTaxiNode then
        return
    end
    local frame = CreateFrame("Frame")
    frame:RegisterEvent("TAXIMAP_OPENED")
    frame:RegisterEvent("UI_INFO_MESSAGE")
    frame:SetScript("OnEvent", function(_, event, _, message)
        if event == "TAXIMAP_OPENED" then
            readFlightMap()
        elseif ERR_NEWTAXIPATH and ns.Plain(message) == ERR_NEWTAXIPATH then
            Flights.Discover()
        end
    end)
    hooksecurefunc("TakeTaxiNode", onTakeOff)
end
