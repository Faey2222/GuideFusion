local _, ns = ...

-- What RestedXP offers beside its steps: running times, and buttons for quest items and
-- targets. RestedXP goes on deciding about them, this only reads its results.
local getRXP = ns.RestedXP.GetRXP
---@type GFSource
local RestedXP = ns.RestedXP.source

---@type table<string, GFTimer>
local timers = {}
local isWatching = false
-- RestedXP starts the timer of a flight this soon after it was taken.
local FLIGHT_START_SECONDS = 1.5

---@param rxp table
local function watchTimers(rxp)
    if isWatching or type(rxp.StartTimer) ~= "function" then
        return
    end
    isWatching = true
    hooksecurefunc(rxp, "StartTimer", function(duration, label)
        -- RestedXP ignores the same calls.
        if type(duration) == "number" and duration > 0 and rxp.RXPFrame:IsShown() then
            local now = GetTime()
            label = label or ""
            -- For a flight it names the point the mouse was on last, which need not be the one that was chosen.
            local info, names = rxp.flightInfo, RXPCData and RXPCData.flightPaths
            local isFlight = info and names and info.dest and names[info.dest] == label
                and now - (info.startFlight or 0) < FLIGHT_START_SECONDS or false
            timers[label] = { text = label, from = now, till = now + duration, isFlight = isFlight }
        end
    end)
    -- Ends early, for example after getting off the flight.
    local bars = LibStub and LibStub("LibCandyBar-3.0", true)
    if bars and bars.RegisterCallback then
        bars.RegisterCallback(timers, "LibCandyBar_Stop", function(_, bar)
            timers[ns.Plain(bar:GetLabel()) or ""] = nil
        end)
    end
end

function RestedXP.GetTimers()
    ---@type GFTimer[]
    local running = {}
    local rxp = getRXP()
    if not rxp or rxp.isOwn then
        return running
    end
    watchTimers(rxp)
    local now = GetTime()
    for label, timer in pairs(timers) do
        if timer.till <= now then
            timers[label] = nil
        else
            running[#running + 1] = timer
        end
    end
    table.sort(running, function(a, b)
        return a.till < b.till or a.till == b.till and a.text < b.text
    end)
    return running
end

-- The attributes that make a secure button do something.
local ATTRIBUTES = { "type", "type1", "item", "spell", "macrotext" }

---@param button table
---@return table<string, string>
local function readAttributes(button)
    ---@type table<string, string>
    local attributes = {}
    for _, name in ipairs(ATTRIBUTES) do
        attributes[name] = button:GetAttribute(name)
    end
    return attributes
end

---@param rxp table
---@param button table
---@return GFActionButton
local function readItem(rxp, button)
    local upgrade, id = button.upgrade, button.itemId
    return {
        kind = "use", name = button.name or "", icon = button.icon:GetTexture(), attributes = readAttributes(button),
        id = tostring(id or button.name) .. (upgrade and upgrade.guid or ""),
        AddTip = function(tooltip)
            if upgrade then
                tooltip:SetHyperlink(upgrade.itemLink)
                tooltip:AddLine(ns.L.BUTTON_UPGRADE)
            elseif button.spell then
                tooltip:SetSpellByID(id)
            elseif button.toy then
                tooltip:SetToyByItemID(id)
            elseif button.macro then
                tooltip:SetText(button.name)
            elseif button.bag or button.invSlot then
                tooltip:SetInventoryItemByID(id)
            else
                tooltip:SetItemByID(id)
            end
        end,
        GetCooldown = id and function()
            local read = button.spell and rxp.GetSpellCooldown or rxp.GetItemCooldown
            local start, duration = read(id)
            if rxp.IsSecretValue(start) or rxp.IsSecretValue(duration) then
                return nil, nil
            end
            return start, duration
        end or nil,
        -- Better gear is put on by RestedXP's own code, not by an attribute.
        AfterClick = upgrade and function(mouseButton, isDown)
            button:GetScript("PostClick")(button, mouseButton, isDown)
        end or nil,
    }
end

---@param window table|nil  one of RestedXP's small windows
---@return boolean
local function isInUse(window)
    return window ~= nil and window.frame ~= nil and window.frame:IsShown()
end

function RestedXP.GetButtons()
    ---@type GFActionButton[]
    local found = {}
    local rxp = getRXP()
    if rxp and rxp.isOwn then
        return rxp.GetButtons()
    end
    local items = rxp and rxp.activeItemWindow
    if isInUse(items) then
        for _, button in ipairs(items.buttonList) do
            if button:IsShown() then
                found[#found + 1] = readItem(rxp, button)
            end
        end
    end
    local targets = rxp and rxp.targeting and rxp.targeting.activeTargetWindow
    if not isInUse(targets) then
        return found
    end
    for _, list in ipairs({ targets.friendlyTargetButtons, targets.enemyTargetButtons }) do
        ---@type GFActionButton[]
        local group = {}
        for _, button in ipairs(list) do
            local data = button:IsShown() and button.targetData
            if data then
                local attributes, own = readAttributes(button), ns.Names.Local(data.name)
                if own and attributes.macrotext then
                    -- With the English name the game would not find anybody.
                    local from, to = attributes.macrotext:find(data.name, 1, true)
                    if from then
                        attributes.macrotext = attributes.macrotext:sub(1, from - 1) .. own .. attributes.macrotext:sub(to + 1)
                    end
                end
                group[#group + 1] = {
                    kind = data.kind == "friendly" and "friend" or "enemy", id = own or data.name, name = own or data.name,
                    attributes = attributes,
                }
            end
        end
        -- RestedXP's order of enemies changes at random.
        table.sort(group, function(a, b) return a.name < b.name end)
        for _, button in ipairs(group) do
            found[#found + 1] = button
        end
    end
    return found
end

---@return string
local function sideOf()
    return UnitFactionGroup("player") == "Horde" and "Horde" or "Alliance"
end

--- The flight masters as the game lists them, for playing without RestedXP and for those it does not know.
---@return GFFlightPoint[]
local function ownFlights()
    ---@type GFFlightPoint[]
    local points = {}
    local flag = sideOf() == "Horde" and 2 or 1
    for id, place in pairs(ns.FlightPoints) do
        if math.floor(place.sides / flag) % 2 == 1 then
            local isKnown = ns.Flights.HasSeen(id) or RXPCData ~= nil and RXPCData.flightPaths ~= nil and RXPCData.flightPaths[id] ~= nil
            points[#points + 1] = {
                flight = id, name = ns.Flights.NameOf(id) or place.name, isKnown = isKnown,
                isMissing = not isKnown and ns.Flights.HasSeenMap(place.instance),
                wx = place.wx, wy = place.wy, instance = place.instance,
            }
        end
    end
    return points
end

function RestedXP.GetFlights()
    ---@type GFFlightPoint[]
    local points = {}
    local rxp = getRXP()
    if rxp and rxp.isOwn then
        return ownFlights()
    end
    local data = rxp and rxp.FPDB and rxp.FPDB[sideOf()]
    if not (data and type(rxp.taxiPos) == "table") then
        return points
    end
    local flag = sideOf() == "Horde" and 2 or 1
    local discovered = RXPCData and RXPCData.flightPaths or {}
    local Flights = ns.Flights
    for instance, places in pairs(rxp.taxiPos) do
        local first, known = #points + 1, 0
        for id, place in pairs(places) do
            if data[id] and math.floor(place.flag / flag) % 2 == 1 then
                local isKnown = discovered[id] ~= nil or Flights.HasSeen(id)
                known = known + (isKnown and 1 or 0)
                points[#points + 1] = {
                    flight = id, name = discovered[id] or data[id].name or "?", isKnown = isKnown, isMissing = false,
                    -- Its x goes north, here x goes west like in HereBeDragons.
                    wx = place.wy, wy = place.wx, instance = instance,
                }
            end
        end
        -- RestedXP notes them as they are found, but nothing from before it was installed.
        if known >= 2 or Flights.HasSeenMap(instance) then
            for i = first, #points do
                points[i].isMissing = not points[i].isKnown
            end
        end
    end
    -- It does not have the new ones of Forever, such as those on Mount Hyjal.
    ---@type table<number, boolean>
    local isListed = {}
    for _, point in ipairs(points) do
        isListed[point.flight] = true
    end
    for _, point in ipairs(ownFlights()) do
        if not isListed[point.flight] then
            points[#points + 1] = point
        end
    end
    return points
end

--- The flight points a line of the guide may mean.
---@param element table
---@return GFFlightPoint[]
local function destinations(element)
    ---@type GFFlightPoint[]
    local found = {}
    if element.tag ~= "fly" or type(element.location) ~= "string" then
        return found
    end
    local rxp = getRXP()
    for _, point in ipairs(RestedXP.GetFlights()) do
        local data = rxp and not rxp.isOwn and rxp.FPDB[sideOf()][point.flight] or ns.FlightPoints[point.flight]
        if (data and data.name or point.name):upper():find(element.location, 1, true) then
            found[#found + 1] = point
        end
    end
    return found
end

--- Where a line of the guide wants to fly to although the character cannot.
---@param element table
---@return GFFlightPoint|nil
function RestedXP.MissingFlight(element)
    local found = destinations(element)
    for _, point in ipairs(found) do
        if not point.isMissing then
            return nil
        end
    end
    return found[1]
end

-- A flight master this close to a place of the step is the one the guide starts from.
local START_YARDS = 200

--- Where a step flies to, if the flight is all that is left to do and the character has the flight point. The guide names
--- the flight master it expects the player at, but any other one that is closer takes them there as well.
---@param step table
---@return GFFlightPoint|nil
---@return table|nil element  the line of the guide
function RestedXP.OpenFlight(step)
    ---@type table|nil
    local flight
    for _, element in ipairs(step.elements or {}) do
        local isPlace = type(element.x) == "number" and type(element.y) == "number"
        if not (element.textOnly or element.optional or element.completed or element.skip) then
            if element.tag == "fly" and not flight then
                flight = element
            elseif element.tag and not isPlace then
                return nil, nil
            end
        end
    end
    ---@type GFFlightPoint|nil
    local goal
    for _, point in ipairs(flight and destinations(flight) or {}) do
        if point.isKnown then
            if goal then
                return nil, nil -- which one is meant shows only on the flight map
            end
            goal = point
        end
    end
    if not goal then
        return nil, nil
    end
    for _, point in ipairs(RestedXP.GetFlights()) do
        for _, element in ipairs(not point.isKnown and step.elements or {}) do
            local yards = element.wx and element.instance and ns.Journey.Distance(point, element)
            if yards and yards < START_YARDS then
                return nil, nil -- the flight master of the guide is still to be found, so it has its reasons
            end
        end
    end
    return goal, flight
end

function RestedXP.FlightSeconds(from, to)
    local rxp = getRXP()
    if rxp and rxp.isOwn then
        return ns.Flights.Seconds(from, to)
    end
    local data = rxp and rxp.FPDB and rxp.FPDB[sideOf()]
    local seconds = data and (data[from] and data[from][to] or data[to] and data[to][from])
    return type(seconds) == "number" and seconds or nil
end
