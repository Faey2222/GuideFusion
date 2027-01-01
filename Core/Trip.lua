local _, ns = ...

local Journey, Walks, Router, Sources, Settings = ns.Journey, ns.Walks, ns.Router, ns.Sources, ns.Settings
local Shape = ns.Shape

-- The way that lies right ahead of the player in the running guide: from the character
-- to the current goal and on to the next ones. Minimap, world map and arrow show it. A
-- place the player picked takes the lead until it is reached.
---@class GFTrip
---@field legs GFTripLeg[]
---@field stops GFTripStop[]     the goals, the current one first
---@field corpse GFNode|nil      the character is dead, nothing else matters then
---@field target GFNode|nil      picked by the player
---@field company GFNode|nil     where somebody goes whom the player accompanies
---@field revision number  grows with every change
local Trip = { legs = {}, stops = {}, revision = 0 }
ns.Trip = Trip

---@class GFTripLeg
---@field points GFPathPoint[]
---@field mode GFTravelMode
---@field isCurrent boolean  the way to the current goal
---@field isFromPlayer boolean|nil  starts at the character

---@class GFTripStop
---@field node GFNode
---@field isCurrent boolean

local LOOK_SECONDS = 0.2
-- So little movement changes nothing about the way.
local LOOK_YARDS = 2
local SYNC_SECONDS = 0.3
-- Farther from the path than this means the player goes another way.
local STRAY_YARDS = 25
local RETRY_SECONDS = 3
-- Not every change of the goal is announced, so the source is asked for it this often.
local ASK_SECONDS = 1
-- Closer goals are always reached on foot. For others a flight or ship may be faster.
local NEAR_YARDS = 1000
-- Faster than any mount: the character stands on a ship.
local SHIP_SPEED, SHIP_YARDS = 16, 60
local ARRIVED_YARDS = 12
-- Goals this close to each other count as one. Never look farther ahead than so many nodes.
local SAME_PLACE_YARDS, MAX_AHEAD = 40, 60
-- A flight this far from its course goes another way than expected.
local OFF_COURSE_YARDS = 200
-- The arrow aims at the way this far ahead, so it does not twitch at every bend.
local AIM_YARDS = 25
-- So far nobody gets between two looks: it was the hearthstone, a portal or the like.
local JUMP_YARDS = 200

---@type GFJourney|nil
local journey
---@type string|nil
local loadedKey
---@type number|nil
local goal
-- The way to the current goal, and the part the character rides on at the moment.
---@type GFTravelSegment[]|nil, number|nil
local route, ride
-- How far the character has got on the course it rides: courses may cross themselves.
local rideIndex = 2
---@type GFFlight|nil
local followed
---@type fun()|nil
local cancelApproach, cancelLeg
local lastSearch, lastAsked, token = 0, 0, 0
---@type GFPathPoint|nil, GFPathPoint|nil
local searchedFrom, lastPlayer
---@type GFPathPoint|nil  the same, but kept while the position is unknown
local lastPlace

---@type GFNode|nil  on foot to where the guide wants to fly
local detour
---@type GFNode|nil  what the source itself points at for the current step
local aim
---@type GFNode|nil  the same as the source said it, even if it turned out to be a node of the journey
local reported
---@type GFSource|nil  the source the way comes from
local leading
---@type number|nil  the step the way is about, even if it has no place of its own
local shownStep
-- The first open task of the step, which is asked for anew after this many seconds.
local TASK_SECONDS = 1
---@type GFNode|nil, number
local purpose, purposeAt = nil, 0

---@return GFPathPoint|nil
local function playerPoint()
    local wx, wy, instance = ns.World.Library():GetPlayerWorldPosition()
    wx, wy, instance = ns.Plain(wx), ns.Plain(wy), ns.Plain(instance)
    if type(wx) ~= "number" or type(wy) ~= "number" or not instance then
        return nil -- instances do not tell the position
    end
    return { wx = wx, wy = wy, instance = instance }
end
Trip.PlayerPoint = playerPoint

---@return boolean
local function isWanted()
    return Settings.Get("minimapRoute") or Settings.Get("worldRoute") or Settings.Get("arrow")
end
Trip.IsWanted = isWanted

--- Mere waypoints and several things to do at one place do not count as further goals.
---@return number|nil  last node that is shown
local function lastAhead()
    if not (journey and goal) then
        return nil
    end
    local left, last = Settings.Get("legsAhead"), goal
    ---@type GFNode
    local place = journey.nodes[goal]
    for i = goal + 1, left > 0 and math.min(#journey.nodes, goal + MAX_AHEAD) or 0 do
        local node = journey.nodes[i]
        if node.kind ~= "path" then
            local yards = Journey.Distance(place, node)
            if not yards or yards > SAME_PLACE_YARDS then
                if left == 0 then
                    break
                end
                left, place = left - 1, node
            end
            last = i
        end
    end
    return last
end

--- Where the player has to go now.
---@return GFNode|nil
function Trip.Goal()
    return Trip.corpse or Trip.target or Trip.company or Trip.OwnGoal()
end

--- Where the player's own guide leads, whatever else has the lead at the moment.
---@return GFNode|nil
function Trip.OwnGoal()
    return detour or aim or journey and goal and journey.nodes[goal] or nil
end

--- Whether something else than the next step of the guide has the lead.
---@return boolean
local function isLedAside()
    return Trip.corpse ~= nil or Trip.target ~= nil or Trip.company ~= nil or detour ~= nil
end

--- What the step window says first about the step: the first task that is still open.
---@return string|nil
local function readTask()
    -- While waiting for the group the way is about an earlier step than the one in the window.
    local state = leading and not ns.Wait.Step() and leading.GetState(0)
    ---@type string|nil
    local first
    for _, each in ipairs(state and state.steps or {}) do
        for _, line in ipairs(each.isMain and each.lines or {}) do
            if not line.isHint and not line.isDone then
                return line.text
            end
            first = first or line.text
        end
    end
    local listed = not first and leading and shownStep and leading.GetStepLines(shownStep)[1]
    return first or listed and listed.text or nil
end

--- The step itself as the purpose, for when the way already leads to the place of a later one.
---@param node GFNode
---@return GFNode
local function ownPurpose(node)
    if not purpose or purpose.step ~= shownStep or purpose.mode ~= node.mode or GetTime() - purposeAt >= TASK_SECONDS then
        local text = readTask()
        purposeAt = GetTime()
        purpose = {
            map = node.map, x = node.x, y = node.y, wx = node.wx, wy = node.wy, instance = node.instance, mode = node.mode,
            kind = node.mode == "walk" and "path" or "travel", step = shownStep --[[@as number]], chapter = 1, title = text, text = text,
        }
    end
    return purpose
end

--- What the player goes there for. It is always about the current step, as the step window is: waypoints on the way say
--- nothing about it, and a step without a place of its own has none, so the way leads to the place of a later one.
---@return GFNode|nil
function Trip.Purpose()
    if isLedAside() or not (journey and goal) then
        return Trip.Goal()
    end
    if aim and (aim.title or aim.text and journey.nodes[goal].step ~= aim.step) then
        return aim
    end
    for i = goal, #journey.nodes do
        local node = journey.nodes[i]
        if shownStep and node.step ~= shownStep then
            break
        elseif node.kind ~= "path" or node.text then
            return node
        end
    end
    return ownPurpose(journey.nodes[goal])
end

--- Whether the way leads to the place of a later step, because the current one has none.
---@return boolean
function Trip.IsAhead()
    local node = not isLedAside() and not aim and journey and goal and journey.nodes[goal]
    return node and shownStep ~= nil and node.step > shownStep or false
end

local function stopSearches()
    token = token + 1
    if cancelApproach then
        cancelApproach()
    end
    if cancelLeg then
        cancelLeg()
    end
    cancelApproach, cancelLeg = nil, nil
end

--- Nearest place on a path.
---@param points GFPathPoint[]
---@param player GFPathPoint
---@param first number|nil  looks only from here on
---@return number yards  distance to the path
---@return number index  the path goes on with this point
---@return GFPathPoint place
local function nearestOn(points, player, first)
    local best, bestIndex, bestPlace = math.huge, 2, points[1]
    for i = first or 2, #points do
        local a, b = points[i - 1], points[i]
        local dx, dy = b.wx - a.wx, b.wy - a.wy
        local length = dx * dx + dy * dy
        local t = length > 0 and ((player.wx - a.wx) * dx + (player.wy - a.wy) * dy) / length or 0
        t = math.max(0, math.min(1, t))
        local x, y = a.wx + dx * t, a.wy + dy * t
        local distance = math.sqrt((player.wx - x) ^ 2 + (player.wy - y) ^ 2)
        if distance < best and a.instance == player.instance and b.instance == player.instance then
            best, bestIndex, bestPlace = distance, i, { wx = x, wy = y, instance = a.instance }
        end
    end
    return best, bestIndex, bestPlace
end

--- A place farther along a path.
---@param points GFPathPoint[]
---@param index number  the path goes on with this point
---@param place GFPathPoint
---@param yards number
---@return number index
---@return GFPathPoint place
local function onward(points, index, place, yards)
    while index <= #points do
        local point = points[index]
        local length = Journey.Distance(place, point) or 0
        if length > yards then
            local share = yards / length
            return index, {
                wx = place.wx + (point.wx - place.wx) * share, wy = place.wy + (point.wy - place.wy) * share,
                instance = place.instance,
            }
        end
        index, place, yards = index + 1, point, yards - length
    end
    return #points, points[#points]
end

--- The rest of a segment, beginning at the character.
---@param segment GFTravelSegment
---@param player GFPathPoint
---@param isRiding boolean
---@return GFPathPoint[]
local function restOf(segment, player, isRiding)
    local yards, index, place = nearestOn(segment.points, player, isRiding and rideIndex or nil)
    if isRiding and yards > OFF_COURSE_YARDS then
        yards, index, place = nearestOn(segment.points, player)
        if yards > OFF_COURSE_YARDS then
            return { player, segment.points[#segment.points] }
        end
    end
    rideIndex = isRiding and index or 2
    if not isRiding then
        -- Nobody walks straight across to the path only to turn there: the way joins it farther ahead.
        index, place = onward(segment.points, index, place, yards)
    end
    local points = { player, place }
    for i = index, #segment.points do
        points[#points + 1] = segment.points[i]
    end
    return points
end

--- Rebuilds the list of legs from what is known by now.
---@param player GFPathPoint|nil
local function rebuild(player)
    ---@type GFTripLeg[]
    local legs = {}
    ---@type GFTripStop[]
    local stops = {}
    local current = Trip.Goal()
    if current then
        for i = ride or 1, player and route and #route or 0 do
            local segment = route[i]
            local isFirst = i == ride or i == 1 and not ride and segment.mode == "walk"
            local points = isFirst and restOf(segment, player --[[@as GFPathPoint]], i == ride) or segment.points
            legs[#legs + 1] = { points = points, mode = segment.mode, isCurrent = true, isFromPlayer = isFirst }
            if segment.board and i ~= ride then
                stops[#stops + 1] = { node = segment.board, isCurrent = #stops == 0 }
            end
        end
        stops[#stops + 1] = { node = current, isCurrent = #stops == 0 }
    end
    if journey and goal and not isLedAside() then
        for i = goal + 1, lastAhead() do
            local from, to = journey.nodes[i - 1], journey.nodes[i]
            if to.kind ~= "path" then
                stops[#stops + 1] = { node = to, isCurrent = false }
            end
            -- The flight the step is about is shown from where the character is, not from where the guide expects them.
            local isShown = aim ~= nil and aim.mode == "fly" and to.mode == "fly" and i == goal + 1
            if to.path and not isShown then
                legs[#legs + 1] = { points = to.path.points, mode = to.mode, isCurrent = false }
            elseif not isShown and to.mode ~= "walk" and from.wx and to.wx and from.instance == to.instance then
                legs[#legs + 1] = { points = Shape.Bow(from, to), mode = to.mode, isCurrent = false }
            end
        end
    end
    Trip.legs, Trip.stops = legs, stops
    Trip.revision = Trip.revision + 1
end

--- Finds the paths behind the current goal, one after the other.
---@param index number
local function findLeg(index)
    if not (journey and goal) or index > lastAhead() then
        cancelLeg = nil
        return
    end
    local current = token
    cancelLeg = Walks.FindLeg(journey.nodes[index - 1], journey.nodes[index], function(isNew)
        if current == token then
            if isNew then
                rebuild(playerPoint())
            end
            findLeg(index + 1)
        end
    end)
end

---@param player GFPathPoint
local function findApproach(player)
    local target = Trip.Goal()
    lastSearch, searchedFrom = GetTime(), player
    if not target or not target.wx or target.mode == "hearth" or target.mode == "death" or ns.Plain(UnitOnTaxi("player")) then
        return
    end
    local yards = Journey.Distance(player, target)
    if yards and yards < ARRIVED_YARDS then
        return
    end
    local current = token
    if cancelApproach then
        cancelApproach()
    end
    ---@param segments GFTravelSegment[]|nil
    local function finish(segments)
        if current == token then
            cancelApproach = nil
            route = segments
            rebuild(playerPoint())
        end
    end
    if target == Trip.corpse then
        -- Spirits take no flight and no ship. Without a known way the arrow points straight there.
        if yards and Router.HasMap(player.instance) then
            cancelApproach = Router.Find(player, target, function(points)
                local path = points and Journey.MakePath(player, target, points)
                finish(path and { { mode = "walk", points = path.points } } or nil)
            end, true)
        end
        return
    end
    if yards and yards <= NEAR_YARDS and Router.HasMap(player.instance) then
        cancelApproach = Router.Find(player, target, function(points)
            local path = points and Journey.MakePath(player, target, points)
            if path or current ~= token then
                finish(path and { { mode = "walk", points = path.points } } or nil)
            else
                -- It may answer at once. What is over must not look like a search that still runs.
                local isAnswered = false
                local cancel = ns.Travel.Find(player, target, function(segments)
                    isAnswered = true
                    finish(segments)
                end)
                cancelApproach = not isAnswered and cancel or nil
            end
        end)
        return
    end
    -- Planning itself takes a moment, and it may answer at once.
    local isCancelled = false
    ---@type fun()|nil
    local cancel
    cancelApproach = function()
        isCancelled = true
        if cancel then
            cancel()
        end
    end
    C_Timer.After(0, function()
        if not isCancelled then
            cancel = ns.Travel.Find(player, target, finish)
        end
    end)
end

---@type number|nil
local knownAhead

--- Forgets the ways found so far and looks for new ones.
---@param isShown boolean
local function restart(isShown)
    stopSearches()
    route, ride, searchedFrom, followed = nil, nil, nil, nil
    rebuild(nil)
    local player = isShown and playerPoint()
    if player and Trip.Goal() then
        findApproach(player)
    end
    if isShown and goal and not isLedAside() then
        findLeg(goal + 1)
    end
end

--- Leads to a place the player picked, nil goes back to the guide.
---@param target GFNode|nil
function Trip.SetTarget(target)
    Trip.target = target
    restart(true)
end

--- Leads to where somebody else goes, nil goes back to the guide.
---@param node GFNode|nil
function Trip.SetCompany(node)
    if node ~= Trip.company then
        Trip.company = node
        if not Trip.corpse then
            restart(true)
        end
    end
end

--- The next place to walk to: where a flight or ship starts, or the goal itself.
---@return GFNode|nil
function Trip.Waypoint()
    local goalNode = Trip.Goal()
    for i = ride and ride + 1 or 1, goalNode and route and #route or 0 do
        if route[i].board then
            return route[i].board
        end
    end
    return goalNode
end

--- What the character flies or sails with at the moment.
---@return GFNode|nil
function Trip.Riding()
    return ride and route and route[ride] and route[ride].board or nil
end

--- The next flight or ship to take. What the character already rides on does not count.
---@return GFNode|nil
function Trip.NextRide()
    local node = Trip.Waypoint()
    return node and node ~= Trip.Goal() and node or nil
end

--- Whether the way is still being looked for.
---@return boolean
function Trip.IsSearching()
    return cancelApproach ~= nil and route == nil
end

--- Where the arrow points and how far it still is.
---@param player GFPathPoint
---@return GFPathPoint|nil aim
---@return number|nil yards      along the way, straight if no way is known
---@return boolean isStraight
function Trip.Aim(player)
    local current, leg = Trip.Waypoint(), Trip.legs[1]
    if not current then
        return nil, nil, true
    end
    if not (leg and leg.isFromPlayer) then
        return current, Journey.Distance(player, current), true
    end
    -- The leg was measured a moment ago. What the character has passed since then lies behind,
    -- and an arrow that looks back at it would tremble.
    local first, place = 2, leg.points[2]
    if #leg.points > 2 then
        local _, index, nearest = nearestOn(leg.points, player, 3)
        first, place = index, nearest
    end
    local beside = Journey.Distance(player, place) or 0
    -- Measured on the path itself: beside it, the arrow still shows where the way goes.
    local _, aim = onward(leg.points, first, place, AIM_YARDS + beside)
    local previous, yards = place, beside
    for i = first, #leg.points do
        yards, previous = yards + (Journey.Distance(previous, leg.points[i]) or 0), leg.points[i]
    end
    return aim, yards, false
end

local isSyncPending = false

--- Whether the guide wants a flight the character does not have.
---@return boolean hasChanged
local function readDetour()
    local place = ns.Flights.Detour()
    if (place and place.name) == (detour and detour.title) then
        return false
    end
    detour = place and {
        wx = place.wx, wy = place.wy, instance = place.instance, mode = "walk", kind = "travel", title = place.name,
        step = goal or 1, chapter = 1,
    } or nil
    return true
end

---@param ref GFGuideRef
---@return boolean hasChanged
local function readAim(ref)
    local source = Sources.Get(ref.sourceId)
    leading = source
    local new = source and source.GetAim and source.GetAim() or nil
    if not reported and not new or source and source.IsSameAim and source.IsSameAim(reported, new) then
        return false
    end
    aim, reported = new, new
    return true
end

--- A step may have several places. The way goes on from the one the source points at. That one still counts once its
--- node has taken the lead instead of the aim, or the next look would lead back to the first place of the step.
---@param index number|nil  first node of the step
---@return number|nil
local function nodeAtAim(index)
    if not (reported and index and journey) then
        return index
    end
    local best, distance = index, math.huge
    for i = index, #journey.nodes do
        local node = journey.nodes[i]
        if node.step ~= reported.step then
            break
        end
        local yards = Journey.Distance(reported, node)
        if yards and yards < distance then
            best, distance = i, yards
        end
    end
    return best
end

--- Reads which step the guide addon is at.
local function sync()
    isSyncPending = false
    local ref, step = Sources.GetActive()
    local leader = ref and Sources.Get(ref.sourceId)
    local isOver = leader and leader.IsOver and leader.IsOver() or false
    if not isWanted() or not ref or not step or isOver then
        journey, loadedKey, goal, detour, aim, reported = nil, nil, nil, nil, nil, nil
        restart(isWanted())
        return
    end
    shownStep, purpose = ns.Wait.Step() or step, nil
    local key = ref.sourceId .. ref.id .. "@" .. ref.revision .. Settings.Get("wayStyle")
    if key ~= loadedKey then
        local source = Sources.Get(ref.sourceId)
        local chapter = source and source.ReadChapter(ref)
        journey = chapter and Journey.Build({ chapter }, ns.Geo.MapName) or nil
        loadedKey, goal, reported = key, nil, nil
    end
    local hasNewAim = readAim(ref)
    local following = nodeAtAim(journey and Journey.NodeForStep(journey, 1, ns.Wait.Step() or step))
    local node = journey and following and journey.nodes[following]
    if aim and aim.isOnRoute and node and node.step == aim.step and (Journey.Distance(aim, node) or math.huge) < 1 then
        -- The node knows more about itself, but not whether the hearthstone or flight before it is over.
        local mode = aim.mode
        aim = nil
        if node.mode ~= "walk" and node.mode ~= mode then
            aim = {}
            for key, value in pairs(node) do
                aim[key] = value
            end
            aim.mode = mode
        end
    end
    local ahead = Settings.Get("legsAhead")
    if readDetour() or hasNewAim or following ~= goal or not journey or ahead ~= knownAhead then
        goal, knownAhead = following, ahead
        restart(true)
    end
end

--- Why the arrow points where it does, for reports of errors.
---@return string[]
function Trip.Explain()
    ---@param node GFNode|nil
    local function describe(node)
        return node and ("%s, map %s, %.1f %.1f, step %s"):format(tostring(node.kind), tostring(node.map),
            (node.x or 0) * 100, (node.y or 0) * 100, tostring(node.step)) or "-"
    end
    local ref, step = Sources.GetActive()
    local source = ref and Sources.Get(ref.sourceId)
    local node = Trip.Goal()
    local leader = node and (node == Trip.corpse and "corpse" or node == Trip.target and "picked place"
        or node == Trip.company and "group member" or node == detour and "detour" or node == aim and "guide addon" or "route") or "nothing"
    ---@type string[]
    local lines = {
        ("%s: %s, step %s, waiting at %s"):format(ns.VERSION, ref and ref.sourceId or "-", tostring(step), tostring(ns.Wait.Step())),
        ("arrow follows: %s (%s)"):format(leader, describe(node)),
        ("guide addon says: %s"):format(describe(reported)),
    }
    local player = playerPoint()
    if player and node and node.map then
        local x, y = ns.World.Library():GetZoneCoordinatesFromWorld(player.wx, player.wy, node.map)
        lines[#lines + 1] = ("character: %.1f %.1f, %.0f yards to the goal"):format((x or 0) * 100, (y or 0) * 100,
            Journey.Distance(player, node) or -1)
    end
    lines[#lines + 1] = ("way: %s parts, %s, looked for %.0f seconds ago%s"):format(route and #route or "no",
        cancelApproach and "still searching" or "not searching", GetTime() - lastSearch, InCombatLockdown() and ", in combat" or "")
    for i, each in ipairs(journey and step and journey.nodes or {}) do
        if each.step >= step and each.step <= step + 1 and #lines < 12 then
            lines[#lines + 1] = ("%s%s"):format(i == goal and "> " or "", describe(each))
        end
    end
    for _, line in ipairs(source and source.ExplainAim and source.ExplainAim() or {}) do
        lines[#lines + 1] = line
    end
    return lines
end

-- Whoever leaves a step and comes right back may do so because the arrow was wrong. What it knew before and afterwards is
-- kept for the search for errors, on this computer only.
local RETURN_SECONDS, SETTLED_SECONDS, MAX_REPORTS = 20, 4, 5
---@type { step: number, at: number, lines: string[] }|nil
local left

--- The player is about to go to another step by hand.
function Trip.NoteLeaving()
    local _, step = Sources.GetActive()
    local before, now = left, GetTime()
    left = step and { step = step, at = now, lines = Trip.Explain() } or nil
    if not (before and step) or before.step == step or now - before.at > RETURN_SECONDS then
        return
    end
    C_Timer.After(SETTLED_SECONDS, function()
        local _, current = Sources.GetActive()
        if current ~= before.step or not GuideFusionRoutes then
            return
        end
        local reports = GuideFusionRoutes.arrowReports or {}
        GuideFusionRoutes.arrowReports = reports
        table.insert(reports, 1, { at = date("%Y-%m-%d %H:%M"), before = before.lines, after = Trip.Explain() })
        reports[MAX_REPORTS + 1] = nil
    end)
end

--- Something changed in the guide addon. Several changes at once cause one update.
function Trip.Refresh()
    if not isSyncPending then
        isSyncPending = true
        C_Timer.After(SYNC_SECONDS, sync)
    end
end

---@type number
local lastLook = 0

--- Finds out whether the character sits on a flight or stands on a ship of the route.
---@param player GFPathPoint
---@return number|nil  place in the route
local function findRide(player)
    local onTaxi = ns.Plain(UnitOnTaxi("player"))
    local seconds = GetTime() - lastLook
    local yards = lastPlayer and Journey.Distance(lastPlayer, player)
    local isFast = yards and seconds > 0 and yards / seconds > SHIP_SPEED
    for i, segment in ipairs(route or {}) do
        if onTaxi and segment.mode == "fly" and i >= (ride or 1) then
            return i
        elseif not onTaxi and segment.mode == "ship" and nearestOn(segment.points, player) < SHIP_YARDS then
            local arrival = Journey.Distance(segment.points[#segment.points], player)
            if isFast or ride == i and not (arrival and arrival < SHIP_YARDS) then
                return i
            end
        end
    end
    return nil
end

--- The character took off, no matter where to: the route is this flight and the way from
--- its end to the goal.
---@param flight GFFlight
---@param goalNode GFNode
---@param player GFPathPoint
local function followFlight(flight, goalNode, player)
    if cancelApproach then
        cancelApproach()
        cancelApproach = nil
    end
    local landing = flight.points[#flight.points]
    ---@type GFTravelSegment
    local segment = {
        mode = "fly", points = flight.points,
        board = ns.Travel.NewBoard("fly", flight.points[1], flight.name, goalNode),
    }
    followed, route, ride, rideIndex = flight, { segment }, 1, 2
    rebuild(player)
    local yards = goalNode.wx and Journey.Distance(landing, goalNode)
    if not goalNode.wx or goalNode.mode == "hearth" or goalNode.mode == "death" or yards and yards < ARRIVED_YARDS then
        return
    end
    local started = token
    cancelApproach = ns.Travel.Find(landing, goalNode, function(segments)
        if started == token and followed == flight then
            route = { segment, unpack(segments or {}) }
            rebuild(playerPoint())
        end
    end)
end

--- The place of a step may become known only after it has begun, when the game or QuestieDB has answered, and it may
--- change once a part of the step is done. The guide addon does not always say so.
local function askAgain()
    local now = GetTime()
    if not loadedKey or not (leading and leading.GetAim and leading.IsSameAim) or now - lastAsked < ASK_SECONDS then
        return
    end
    lastAsked = now
    if not leading.IsSameAim(reported, leading.GetAim()) then
        Trip.Refresh()
    end
end

--- Keeps the way up to date while the player moves.
function Trip.Look()
    askAgain()
    local player = playerPoint()
    local corpse = ns.Corpse.Read(player)
    if corpse ~= Trip.corpse then
        Trip.corpse = corpse
        restart(isWanted())
    end
    local current = Trip.Goal()
    if not current or not isWanted() then
        return
    end
    if not player then
        if #Trip.stops > 0 then
            Trip.legs, Trip.stops, Trip.revision = {}, {}, Trip.revision + 1
        end
        lastPlayer = nil
        return
    end
    if reported and reported.reach and leading and leading.PassPlace and not isLedAside() and not ns.Plain(UnitOnTaxi("player"))
        and (Journey.Distance(player, reported) or math.huge) <= reported.reach and leading.PassPlace() then
        Trip.Refresh()
    elseif reported and reported.reach and leading and leading.IsSameAim and leading.GetAim and not leading.IsSameAim(reported, leading.GetAim()) then
        Trip.Refresh() -- from here another place of the step is next
    end
    local yards = Trip.target and not Trip.corpse and Journey.Distance(player, current)
    if yards and yards < ARRIVED_YARDS then
        Settings.PlaySound("arrived")
        Trip.SetTarget(nil)
        return
    end
    local jumped = lastPlace and (Journey.Distance(lastPlace, player) or math.huge) > JUMP_YARDS
    lastPlace = player
    if jumped and not ride and not ns.Plain(UnitOnTaxi("player")) then
        lastPlayer, lastLook = player, GetTime()
        restart(true) -- the old way means nothing here
        return
    end
    if not ride and lastPlayer and Journey.Distance(lastPlayer, player) == 0 then
        lastLook = GetTime()
        return
    end
    local walked = lastPlayer and Journey.Distance(lastPlayer, player)
    if not ride and route and walked and walked < LOOK_YARDS then
        return
    end
    local isFlying = ns.Plain(UnitOnTaxi("player"))
    local flight = isFlying and ns.Flights.Current() or nil
    if flight and followed ~= flight then
        lastPlayer, lastLook = player, GetTime()
        followFlight(flight, current, player)
        return
    end
    local before = ride
    ride = findRide(player)
    lastPlayer, lastLook = player, GetTime()
    if before and not ride then
        restart(true) -- arrived somewhere, from here on everything is new
        return
    end
    if ride or isFlying then
        if not ride then
            route = nil -- on the way to an unknown place, the old way means nothing
        end
        rebuild(player)
        return
    end
    local first = route and route[1]
    local strayed = not first or nearestOn(first.points, player) > STRAY_YARDS
    -- Where no way was found, only a new place makes another search worthwhile.
    local moved = searchedFrom and Journey.Distance(searchedFrom, player)
    if strayed and (not moved or moved > STRAY_YARDS) and not cancelApproach and GetTime() - lastSearch >= RETRY_SECONDS then
        findApproach(player)
    end
    rebuild(player)
end

local clock = 0
local ticker = CreateFrame("Frame")
ticker:SetScript("OnUpdate", function(_, elapsed)
    clock = clock + elapsed
    if clock >= LOOK_SECONDS then
        clock = 0
        Trip.Look()
    end
end)
Settings.OnChange(Trip.Refresh)
