-- The quest routes of the real DungeonJournal become guides, its own arrow stays away.
local J, D, R, A, T, S = ForeverDungeonJournal_NS, GF.DungeonJournal, GF.Routes, GF.RouteAdapter, GF.Tabs, GF.Settings
DONE, LOG = {}, {}
RXPNS.IsOnQuest = function(id) return LOG[id] end
RXPNS.IsQuestTurnedIn = function(id) return DONE[id] end
RXPNS.IsQuestComplete = function() return false end
J.QuestTurnedIn = function(id) return DONE[id] == true end
J.IsQuestInLog = function(id) return LOG[id] == true end
J.IsQuestFinished = function() return false end
local pointed = 0
J.FollowWaypoint = function(_, spot) if spot then pointed = pointed + 1 end end -- draws its arrow
StaticPopupDialogs = false -- its questions beforehand need an answer
RXPNS.SaveGuideProgress = function(guide, step) RXPCData.guideProgress[guide.key] = { step = step, stepId = guide.steps[step].stepId } end
RXPNS.GetGuideProgress = function(guide) local p = RXPCData.guideProgress[(guide or RXPNS.currentGuide).key] return p and p.step or 1, p and p.stepId end
local loaded
RXPNS.LoadGuide = function(_, guide) loaded = guide RXPNS.currentGuide = RXPNS.ProcessGuideTable(guide) end

--- What a step says, without colours.
local function textOf(step)
    local lines = {}
    for _, e in ipairs(step.raw.elements) do
        assert(not (type(e.text) == "string" and e.text:find("cff%x%x%x%x%x%x") and not e.text:find("|cff")), e.text)
        lines[#lines + 1] = e.tag == "complete" and "complete " .. e.questId or e.tag == "collect" and "collect " .. e.id or e.text or ""
    end
    return table.concat(lines, "; ")
end

local names = {}
for name in pairs(J.ROUTE_DUNGEONS) do names[#names + 1] = name end
table.sort(names)
local built, steps = 0, 0
local problems = #RXPNS.errorLog
for _, name in ipairs(names) do
    local route = D.Build({ name })
    if route then
        built, steps = built + 1, steps + #route.entries
        assert(#route.entries == #route.steps, name .. " lost steps: " .. #route.steps .. " -> " .. #route.entries)
        -- everything the journal leads to is in, in its order
        local at = {}
        for i, e in ipairs(route.entries) do
            assert(textOf(e.step):find("%w"), name .. " step " .. i .. " says nothing")
            for _, id in ipairs(e.step.accepts) do
                assert(not at["take:" .. id], name .. " accepts twice: " .. id)
                at["take:" .. id] = i
            end
            for _, id in ipairs(e.step.turnins) do
                assert(not at["turn:" .. id], name .. " turns in twice: " .. id)
                assert(at["take:" .. id] and at["take:" .. id] < i, name .. " turns in before accepting: " .. id)
                at["turn:" .. id] = i
            end
        end
        local doors = {}
        for i, e in ipairs(route.entries) do if e.step.raw.gfdungeon then doors[#doors + 1] = i end end
        for _, stop in ipairs(J.RoutePlan(name)) do
            if stop.id:find("^take:%d+$") or stop.id:find("^turn:%d+$") then
                assert(at[stop.id], name .. " forgets " .. stop.id)
                for needed in pairs(stop.after) do
                    assert(not at[needed] or at[needed] <= at[stop.id], name .. " misplaces " .. stop.id)
                end
                -- the dungeon lies between accepting and turning in
                if stop.after.entrance then
                    local id = tonumber(stop.id:match("%d+"))
                    local start, isBetween = at["take:" .. id], false
                    for _, door in ipairs(doors) do isBetween = isBetween or door < at[stop.id] and door > start end
                    local isInside = not stop.after["take:" .. id] and doors[1] < start
                    isBetween = isBetween or isInside or #GF.QuestData.Objectives(id) == 0
                    assert(isBetween, name .. " without a run: " .. stop.id)
                end
            end
        end
        if name == "Blackrock Depths" and PLAYER.level == 58 then assert(#doors >= 2, "a single run") end
    end
end
assert(#RXPNS.errorLog == problems, RXPNS.errorLog[#RXPNS.errorLog])
assert(built >= (PLAYER.level == 58 and 20 or 5), built)
print(("  %d dungeons, %d steps"):format(built, steps))

-- the button of the journal
D.Install()
local function openByButton(name) J.ToggleRoute(name) RunTimers() end
local function anyArrow() for _, name in ipairs(names) do if J.IsRouteOn(name) then return name end end end
local function count() local n = 0 for _ in pairs(R.list) do n = n + 1 end return n end
local first = PLAYER.faction == "Horde" and "Zul'Farrak" or "The Deadmines"
openByButton(first)
assert(loaded and loaded.gfroute, "no guide was opened") assert(not anyArrow(), "the arrow of the journal is on")
assert(count() == 1) local route = R.list[loaded.gfroute] assert(route.origin == "journal:" .. first)
assert(#T.List() == 1)
assert(#J.RouteGroupNames() == 0 and not next(ForeverDungeonJournalCharacterDB.trackedDungeons or {}), "the journal follows the dungeon")
print("  " .. route.chapterNames[1] .. ": " .. textOf(route.entries[1].step))

-- it stands out in bronze: window, tabs, arrow and route, but not the main window or own guides
do
    local Theme, SW, Arrow, Sources = GF.Theme, GF.StepWindow, GF.Arrow, GF.Sources
    local ref = A.RefOf(route, 1)
    assert(R.IsForeign(ref) and not R.IsForeign(nil))
    local origin = route.origin route.origin = nil assert(not R.IsForeign(ref), "an own route is not foreign") route.origin = origin
    SW.Create() GF.Arrow.Create()
    local getActive, active = Sources.GetActive, nil
    Sources.GetActive = function() return active, 1 end
    local function shown(texture) local c = {} texture.SetVertexColor = function(_, ...) c[1], c[2], c[3] = ... end return c end
    local line, blue, bronze = shown(SW.frame.underline), Theme.colors.accent, Theme.bronze.accent
    local function is(c, color) return c[1] == color[1] and c[2] == color[2] and c[3] == color[3] end
    local mainBlue = blue[1]
    SW.Read() assert(not Theme.isForeign, "bronze without a guide")
    active = ref SW.Read()
    assert(Theme.isForeign and is(line, bronze) and is(Theme.guide.accent, bronze), "the window stays blue")
    assert(is(Theme.LegColor("walk", true), bronze) and is(Theme.LegColor("walk"), Theme.modes.walk) and is(Theme.LegColor("fly", true), Theme.modes.fly))
    S.Set("lineColor", "green") assert(is(Theme.LegColor("walk", true), Theme.lineColors.green), "the picked colour is lost") S.Set("lineColor", "cyan")
    assert(blue[1] == mainBlue, "the main window changed")
    -- the strip names the addon, and explanations of the window are bronze as well
    local strip, Tip = SW.origin, GF.Tip
    assert(strip and strip:IsShown() and strip.text:GetText():find("DungeonJournal"), "no origin")
   
    strip.scripts.OnEnter(strip) assert(Tip:IsShown() and Tip:IsOwned(strip))
    local tipFrame = nil for i = #ALL_FRAMES, 1, -1 do if ALL_FRAMES[i].strata == "TOOLTIP" then tipFrame = ALL_FRAMES[i] break end end
    if tipFrame then
        local ground = {} tipFrame.SetBackdropColor = function(_, ...) ground = { ... } end
        strip.scripts.OnEnter(strip) assert(is(ground, Theme.bronze.panel), "a blue tooltip on bronze")
        Tip:SetOwner(UIParent, "ANCHOR_TOP") assert(is(ground, Theme.colors.panel), "a bronze tooltip elsewhere")
        tipFrame.SetBackdropColor = nil
    end
    Tip:Hide()
    S.Set("trackerView", "ultra") assert(not strip:IsShown()) S.Set("trackerView", "full") assert(strip:IsShown())
    -- hidden window: arrow and route still follow the guide
    S.Set("tracker", false) active = nil SW.Read() assert(not Theme.isForeign and is(line, blue)) active = ref SW.Read() assert(Theme.isForeign) S.Set("tracker", true)
    active = nil SW.Read() assert(not Theme.isForeign and is(line, blue) and is(Theme.guide.background, Theme.colors.background), "stays bronze")
    assert(not SW.origin:IsShown(), "names an addon for no reason")
    Sources.GetActive = getActive SW.Read()
end

-- a second click renews it from the first step instead of adding another one
local quest = route.entries[1].step.accepts[1]
RXPNS.SaveGuideProgress(loaded, 5) LOG[quest] = true
openByButton(first)
assert(count() == 1 and #T.List() == 1 and R.list[loaded.gfroute] == route)
assert(RXPNS.GetGuideProgress(loaded) == 1)
for _, e in ipairs(route.entries) do assert(not tContains(e.step.accepts, quest), "accepted already") end
LOG[quest] = nil

-- it survives a reload, and a level up leaves the order alone
local restored = assert(R.Load(route.id)) assert(#restored.entries == #route.entries and restored.origin == route.origin)
local before = #route.entries
PLAYER.level = PLAYER.level + 1 assert(not R.Replan(route)) PLAYER.level = PLAYER.level - 1 assert(#route.entries == before)

-- another dungeon gets a tab of its own, all wings share one guide
if PLAYER.level == 58 then
    openByButton("Dire Maul: West")
    assert(count() == 2 and #T.List() == 2, count()) assert(not anyArrow())
    local maul = R.list[loaded.gfroute] assert(maul.name == "Dire Maul", maul.name) assert(maul.chapterNames[1]:find("^54%-60 "), maul.chapterNames[1])
    local doors = 0 for _, e in ipairs(maul.entries) do for _, x in ipairs(e.step.raw.elements) do doors = doors + (x.tag == "subzone" and 1 or 0) end end
    assert(doors >= 2, doors)
    openByButton("Dire Maul: East") assert(count() == 2 and #T.List() == 2)
end

-- not in combat, and nothing without quests
MOCK_COMBAT = true local n, active = count(), loaded openByButton("Wailing Caverns") assert(count() == n and loaded == active and not anyArrow()) MOCK_COMBAT = nil
assert(pointed == 0, "the journal showed its arrow")

-- switched off, the journal leads as before; switched on again its arrow gives way
S.Set("journalRoute", false)
openByButton("Uldaman") if PLAYER.level == 58 then assert(anyArrow() == "Uldaman") end
assert(count() == n)
S.Set("journalRoute", true)
if PLAYER.level == 58 then
    openByButton("Maraudon") assert(not anyArrow(), "two leaders") assert(count() == n + 1)
end
-- a failure must not leave the player without any help
do
    local build = D.Build
    D.Build = function() error("broken") end
    local handler = geterrorhandler geterrorhandler = function() return function() end end
    openByButton(first) assert(anyArrow() == first, "nobody leads")
    D.Build, geterrorhandler = build, handler
end
