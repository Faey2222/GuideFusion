-- Without RestedXP and without the library it brings along: a dynamic guide is made, started
-- and played to its end by GuideFusion's own engine.
local E, I, A, R, Q = GF.Engine, GF.Ideal, GF.RouteAdapter, GF.Routes, GF.QuestData
local source = GF.Sources.Get("restedxp")
assert(RXP == nil and LibStub == nil and E.IsActive() and source.IsAvailable())
GuideFusionDB = {}
R.OnEvent("PLAYER_LOGIN") RunTimers()

-- the game around it
DONE, LOG, GOALS, ITEMS, SEEN = {}, {}, {}, setmetatable({}, { __index = function() return 1 end }), {}
local place = { wx = 0, wy = 0, instance = 1 }
function UnitPosition() return place.wy, place.wx, 0, place.instance end
C_QuestLog = {
    IsQuestFlaggedCompleted = function(id) return DONE[id] == true end, IsOnQuest = function(id) return LOG[id] == true end,
    IsComplete = function() return false end, GetTitleForQuestID = function(id) return "Quest " .. id end,
    GetQuestObjectives = function(id)
        local list = {}
        for i = 1, 8 do list[i] = { text = "x", finished = GOALS[id .. ":" .. i] == true, numFulfilled = 0, numRequired = 1 } end
        return list
    end,
}
C_Item = {
    GetItemCount = function(id) return ITEMS[id] or 0 end, GetItemNameByID = function(id) return "Item " .. id end,
    GetItemSpell = function(id) return "Spell " .. id end, GetItemIconByID = function(id) return id end,
}
local isInside, area = false, "Nowhere"
function IsInInstance() return isInside, isInside and "party" or "none" end
function GetSubZoneText() return area end function GetZoneText() return area end function GetRealZoneText() return area end
function UnitXP() return 0 end
function UnitXPMax() return GF.Composer.Needed(PLAYER.level) end

-- geometry equals that of the library
do
    local World, zones = GF.World, 0
    for map, b in pairs(REAL_BOUNDS) do
        for _, p in ipairs({ { 0, 0 }, { 0.3, 0.8 }, { 1, 1 } }) do
            local wx, wy, instance = HBD_REAL:GetWorldCoordinatesFromZone(p[1], p[2], map)
            local x, y, i = World.own:GetWorldCoordinatesFromZone(p[1], p[2], map)
            assert(math.abs(wx - x) < 0.01 and math.abs(wy - y) < 0.01 and i == instance, map)
            local px, py = World.own:GetZoneCoordinatesFromWorld(x, y, map)
            assert(math.abs(px - p[1]) < 1e-6 and math.abs(py - p[2]) < 1e-6)
        end
        zones = zones + 1
    end
    assert(zones > 40 and World.Library() == World.own)
    local x, y = World.own:GetAzerothWorldMapCoordinatesFromWorld(0, 0, 1)
    assert(x > 0 and x < 1 and y > 0 and y < 1)
    place.wx, place.wy = 12, 34
    local player = GF.Trip.PlayerPoint()
    assert(player.wx == 12 and player.wy == 34 and player.instance == 1)
end

-- an empty addon leads to the one thing it can do
local W = GF.MainWindow
local journal = ForeverDungeonJournal_NS ForeverDungeonJournal_NS = nil
W:Toggle() W.frame:Hide() W.journey = nil W.frame:Show()
assert(#GF.Sources.GetGuides() == 0 and W.category == "ideal")
local function shows(text) for _, row in ipairs(W:IdealRows()) do if row.text == text then return true end end return false end
assert(shows(GF.L.IDEAL_ALONE_NOTE) and not shows(GF.L.IDEAL_MIXED))
local menu = GF.GuideMenu.Rows()
assert(menu[1].text == GF.L.NO_GUIDES_YET and menu[2].text == GF.L.IDEAL_MENU)
ForeverDungeonJournal_NS = journal
if journal then -- its dungeon quests can be started without any other guide addon
    local refs = GF.Sources.GetGuides() assert(#refs >= 15 and not GF.Sources.HasOthers())
    for _, ref in ipairs(refs) do assert(ref.sourceId == "journal") end
    local rows = GF.GuideMenu.Rows() assert(rows[#rows].submenu and #rows[#rows].submenu() == #refs)
end
-- nothing about windows that are not there, whatever was chosen before
for _, page in ipairs(GF.Settings.PAGES) do for _, group in ipairs(page.groups) do for _, item in ipairs(GF.Settings.Shown(group)) do assert(not item.key:find("^other")) end end end
GF.Settings.Set("otherButtons", true) GF.Settings.Set("otherPins", true)
assert(GF.Settings.Get("otherButtons") == false and GF.Settings.Get("otherPins") == false)
GF.StepWindow.TidyUp()

-- flight points come from the game's data, the known ones from the open flight map
do
    local flights, count = source.GetFlights(), 0
    for _, point in ipairs(flights) do assert(not point.isKnown and point.wx) count = count + 1 end
    assert(count > 20, count)
    local from, to = unpack(PLAYER.faction == "Horde" and { 25, 23 } or { 2, 4 })
    GF.Flights.HasSeen(from) GuideFusionRoutes.flights.points = { [from] = true, [to] = true }
    local seconds = assert(source.FlightSeconds(from, to), "no flight")
    assert(seconds > 30 and seconds < 600, seconds)
    print(("  %d flight points, first flight %.0f s"):format(count, seconds))
end

local route
I.Create({ target = PLAYER.level + 8, dungeons = {}, guides = false }, function() end, function(r, err) route = assert(r, err) end)
RunTimers()
route.name = "Alone"
local changes = { guide = 0, step = 0 }
source.OnGuideChanged(function() changes.guide = changes.guide + 1 end)
source.OnStepChanged(function() changes.step = changes.step + 1 end)
assert(R.Start(route)) RunTimers()
assert(A.Progress() == route.id and changes.guide == 1 and changes.step >= 1)
local active, index = source.GetActive()
assert(active and index == 1 and #source.GetGuides() == #route.chapterNames)

local function fire(event, ...) E.OnEvent(event, ...) RunTimers() end

--- Does what one line asks for, the way the game reports it.
local function fulfil(element)
    if element.tag == "accept" then LOG[element.questId] = true fire("QUEST_ACCEPTED", element.questId)
    elseif element.tag == "turnin" then LOG[element.questId] = nil fire("QUEST_TURNED_IN", element.questId) DONE[element.questId] = true
    elseif element.tag == "complete" then LOG[element.questId] = LOG[element.questId] or not DONE[element.questId] or nil GOALS[element.questId .. ":" .. element.obj] = true fire("QUEST_LOG_UPDATE")
    elseif element.tag == "collect" then ITEMS[element.id] = element.qty fire("BAG_UPDATE_DELAYED")
    elseif element.tag == "xp" then PLAYER.level = math.max(PLAYER.level, element.level) fire("PLAYER_LEVEL_UP")
    elseif element.tag == "goto" then place = { wx = element.wx, wy = element.wy, instance = element.instance } fire("ZONE_CHANGED")
    elseif element.tag == "subzone" then area = element.map fire("ZONE_CHANGED")
    else error("cannot do " .. tostring(element.tag)) end
end

--- Plays the guide until a condition holds or it is over.
local function play(isEnough)
    local steps, kinds = 0, {}
    for _ = 1, 4000 do
        local guide, at = E.currentGuide, E.GetGuideProgress()
        local step = guide.steps[at]
        if isEnough and isEnough(guide, at) or step.completed and not guide.next and at == #guide.steps then return steps, kinds end
        local state = assert(source.GetState(3), "no state")
        assert(state.step == at and state.total == #guide.steps and #state.steps > 0)
        assert(#state.steps[1].lines > 0 and strtrim(state.steps[1].lines[1].text) ~= "", "silent step")
        assert(source.GetStepLines(at))
        for _, button in ipairs(source.GetButtons()) do SEEN[button.kind] = (SEEN[button.kind] or 0) + 1 end
        local before = guide.key .. at
        for _, element in ipairs(step.elements) do
            if E.currentGuide.key .. E.GetGuideProgress() ~= before then break end
            if not element.textOnly and not element.completed and element.tag then
                fulfil(element) kinds[element.tag] = (kinds[element.tag] or 0) + 1
            end
        end
        if E.currentGuide.key .. E.GetGuideProgress() == before and not step.completed then
            for _, element in ipairs(step.elements) do if element.tag == "goto" and not element.lowPrio then fulfil(element) end end
        end
        assert(step.completed or E.currentGuide.key .. E.GetGuideProgress() ~= before, ("stuck at %s step %d"):format(guide.name, at))
        steps = steps + 1
    end
    error("never ends")
end

local isLate = function(_, at) return at >= 12 end
local played = play(isLate)
local _, reached = source.GetActive()
assert(played > 3 and reached >= 12, ("%d steps played, at %d of %d in %s"):format(played, reached, #E.currentGuide.steps, E.currentGuide.name))
do -- back to a finished step: it stays there until the player goes on
    source.SetStep(reached - 3) RunTimers()
    assert(select(2, source.GetActive()) == reached - 3)
    fire("QUEST_LOG_UPDATE") assert(select(2, source.GetActive()) == reached - 3, "ran away")
    source.GoToStep(1) RunTimers()
    assert(select(2, source.GetActive()) > reached - 3)
    source.SetStep(reached) RunTimers()
end
do -- ticking a line off by hand and taking it back
    local guide, at = E.currentGuide, E.GetGuideProgress()
    local lines = source.GetState(1).steps[1].lines
    local ticks = {}
    for _, line in ipairs(lines) do if line.Toggle and not line.isDone then ticks[#ticks + 1] = line end end
    if #ticks > 1 then
        ticks[1].Toggle(true) assert(E.GetGuideProgress() == at)
        ticks[1].Toggle(false) assert(E.GetGuideProgress() == at)
    end
    for _, line in ipairs(ticks) do line.Toggle(true) end
    assert(E.GetGuideProgress() > at or E.currentGuide ~= guide, "ticks do not count")
end

-- a reload: only the saved variables stay
do
    local id, uid = A.Progress()
    R.OnEvent("PLAYER_LOGOUT")
    assert(GuideFusionRoutes.active == id and GuideFusionRoutes.uid == uid)
    local saved = { GuideFusionRoutes, GuideFusionDB }
    GF = {} RELOAD()
    GuideFusionRoutes, GuideFusionDB = unpack(saved)
    E, A, R, Q = GF.Engine, GF.RouteAdapter, GF.Routes, GF.QuestData
    source = GF.Sources.Get("restedxp")
    assert(E.currentGuide == nil)
    R.OnEvent("PLAYER_LOGIN") RunTimers()
    local again, at = A.Progress()
    assert(again == id and at == uid, ("%s/%s instead of %s/%s"):format(tostring(again), tostring(at), id, uid))
end

local steps, kinds = play()
local text = {} for tag, count in pairs(kinds) do text[#text + 1] = tag .. " " .. count end table.sort(text)
print(("  played %d steps to the end: %s"):format(played + steps, table.concat(text, ", ")))
assert(kinds.accept > 5 and kinds.turnin > 5 and kinds.complete > 5 and SEEN.friend and SEEN.enemy)
print(("  buttons: %d to talk to, %d to fight, %d items"):format(SEEN.friend, SEEN.enemy, SEEN.use or 0))

-- steps written here can be read by RestedXP later on, and stopping clears everything
local raw = R.list[(A.Progress())].entries[1].step.raw
assert(type(raw.gfsource) == "string" and raw.gfsource:find("^step\n"))
A.Stop() RunTimers()
assert(A.Progress() == nil and source.GetActive() == nil and source.GetState(1) == nil)

-- a dungeon: the door counts for all wings
do
    local own = A.MakeSteps({ { kind = "enter", dungeon = { area = 2437, name = "Ragefire Chasm" }, quests = {}, place = { name = "", map = 1411, x = 50, y = 50 } },
        { kind = "grind", level = 60, quests = {} } }, 1)
    assert(own[1].raw.gfdungeon == "Ragefire Chasm")
    local guide = { group = "T", name = "T", steps = { own[1].raw, own[2].raw } }
    for i, step in ipairs(guide.steps) do step.stepId = i end
    E.AddGuide(guide) E:LoadGuide(guide) RunTimers() area = "Nowhere"
    if E.GetGuideProgress() == 1 then isInside = true fire("ZONE_CHANGED_NEW_AREA") isInside = false end
    assert(E.GetGuideProgress() == 2, "not inside")
end

-- the quest routes of DungeonJournal start and are played as well
if ForeverDungeonJournal_NS then
    local J, D = ForeverDungeonJournal_NS, GF.DungeonJournal
    J.QuestTurnedIn = function(id) return DONE[id] == true end
    J.IsQuestInLog = function(id) return LOG[id] == true end
    J.IsQuestFinished = function() return false end
    local count = 0
    for name in pairs(J.ROUTE_DUNGEONS) do
        local journey = D.Build({ name })
        if journey and #journey.entries > 0 then
            count = count + 1
            assert(R.Start(journey)) RunTimers()
            assert(A.Progress() == journey.id and #source.GetState(2).steps > 0, name)
            assert(source.ReadChapter((source.GetActive())))
        end
    end
    print(("  %d routes of DungeonJournal started"):format(count))
    assert(count > 0)
end

-- and close when their last step is done, with the own engine as well
if ForeverDungeonJournal_NS then
    local route = R.list[(A.Progress())]
    local id = route.id
    source.SetStep(#E.currentGuide.steps) RunTimers() GF.Ending.Look() GF.Ending.Look() assert(R.list[id], "closed too early")
    for _, step in ipairs(E.RXPFrame.activeSteps) do
        for _, element in ipairs(step.elements) do element.skip = true end
        step.completed = true
    end
    GF.Ending.Look() GF.Ending.Look() RunTimers()
    assert(not R.list[id] and not A.Progress() and GuideFusionToast:IsShown(), "stays at the last step")
end
