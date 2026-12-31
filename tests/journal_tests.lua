-- The quest routes of the real DungeonJournal become guides, its own arrow stays away.
local J, D, R, A, T, S = ForeverDungeonJournal_NS, GF.DungeonJournal, GF.Routes, GF.RouteAdapter, GF.Tabs, GF.Settings
DONE, LOG = {}, {}
RXPNS.IsOnQuest = function(id) return LOG[id] end
RXPNS.IsQuestTurnedIn = function(id) return DONE[id] end
RXPNS.IsQuestComplete = function() return false end
J.QuestTurnedIn = function(id) return DONE[id] == true end
J.IsQuestInLog = function(id) return LOG[id] == true end
J.IsQuestFinished = function() return false end
do -- it never takes a flight by itself
    local taken, kept = 0, TakeTaxiNode TakeTaxiNode = function() taken = taken + 1 end
    assert(J.TakeRouteFlight, "the journal flies in another way") J.TakeRouteFlight(1) assert(taken == 0) TakeTaxiNode = kept
end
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

-- they stand in the lists without the journal being opened: looking makes nothing, starting makes one route
do
    local Src, Fav, C = GF.Sources, GF.Favorites, GF.Sources.Get("journal")
    local function made() local n = 0 for _ in pairs(R.list) do n = n + 1 end return n end
    assert(C and C.IsAvailable() and made() == 0)
    local refs, store = C.GetGuides(), J.RouteCommit.Store()
    assert(#refs >= 15, #refs)
    local clock, slowest, filled, wings = PY_CLOCK(), 0, 0, 0
    store["Uldaman"] = "mark"
    for _, ref in ipairs(refs) do
        local at = PY_CLOCK()
        local chapter, err = C.ReadChapter(ref) assert(chapter, err) slowest = math.max(slowest, PY_CLOCK() - at)
        assert(#chapter.dungeons >= 1 and chapter.ref == ref, ref.name)
        filled = filled + (#chapter.nodes > 0 and 1 or 0) wings = wings + (#ref.handle.names > 1 and 1 or 0)
    end
    assert(store["Uldaman"] == "mark") store["Uldaman"] = nil assert(not next(store), "leaves marks in the journal")
    print(("  %d offered, %d with quests, all read in %.0f ms, slowest %.0f ms"):format(#refs, filled, PY_CLOCK() - clock, slowest))
    assert(filled >= (PLAYER.level == 58 and 15 or 4) and wings >= 1 and made() == 0 and not loaded, "looking made something")
    for i = 2, #refs do assert(refs[i].id ~= refs[i - 1].id) end
    local fits = 0 for _, a in ipairs(GF.Advisor.Recommend(Src.GetGuides(), PLAYER.level)) do fits = fits + (a.ref.sourceId == "journal" and 1 or 0) end
    assert(fits > 0 and fits < #refs, "the journal's guides are not recommended by level: " .. fits)
    assert(not Src.CanAdapt(refs[1]) and R.IsForeign(refs[1]) and R.OriginName(refs[1]) == "DungeonJournal")
    local wanted, empty for _, ref in ipairs(refs) do if #C.ReadChapter(ref).nodes > 0 then wanted = wanted or ref else empty = ref end end
    if empty then local ok, err = Src.Activate(empty) assert(not ok and err and made() == 0) end
    MOCK_COMBAT = true assert(not Src.Activate(wanted) and made() == 0) MOCK_COMBAT = nil
    -- through the window: list, look, star, start
    local W = GF.MainWindow W:Toggle() RunTimers() W:ShowCategory("all") W:Open(wanted) RunTimers()
    assert(W.journey and #W.journey.nodes > 0 and made() == 0 and not W.adaptButton:IsShown())
    Fav.Toggle(wanted) W:StartGuide() RunTimers()
    assert(made() == 1 and loaded and loaded.gfroute and W:IsActiveRef(), "the list did not start it")
    local route = R.list[loaded.gfroute] assert(route.origin == wanted.id)
    assert(Fav.Has(W.ref) and not Fav.Has(wanted), "the star is lost")
    assert(#C.GetGuides() == #refs - 1) for _, ref in ipairs(C.GetGuides()) do assert(ref.id ~= wanted.id, "listed twice") end
    T.Sync() assert(#T.List() == 1 and T.List()[1].id == A.RefOf(route, 1).id)
    -- the started one and the offered ones stand below one title, also in the menu
    local under for _, r in ipairs(GF.GuideMenu.Rows()) do if r.text == "DungeonJournal" then assert(not under, "two titles") under = r end end
    if under then local texts = {} for _, r in ipairs(under.submenu()) do texts[r.text] = r end
        assert(not texts[GF.Theme.RouteName(route.name)] and texts[(GF.L.JOURNAL_GROUP:gsub("^DungeonJournal: ", ""))], "listed twice in the menu") end
    local all for _, g in ipairs(GF.Origins.Offered()) do all = g.name == GF.L.JOURNAL_GROUP and g or all end assert(#all.refs == #refs)
    -- beside it another one, and deleted ones are offered again
    local other for _, ref in ipairs(C.GetGuides()) do if #C.ReadChapter(ref).nodes > 0 then other = ref break end end
    assert(T.Open(other)) RunTimers() assert(made() == 2 and #T.List() == 2, #T.List())
    for _, r in ipairs({ unpack((function() local l = {} for _, x in pairs(R.list) do l[#l + 1] = x end return l end)()) }) do R.Delete(r) end
    assert(made() == 0 and #C.GetGuides() == #refs, "deleted ones are gone")
    if W.frame:IsShown() then W:Toggle() end
    GuideFusionRoutes.tabs, loaded = nil, nil RXPNS.LoadGuide(RXPNS, RXPNS.emptyGuide or { empty = true, steps = {} }) loaded = nil
end

-- two players in a group: each has a route made for themselves, the steps are found by their quests
do
    local C = GF.Sources.Get("journal")
    local ref for _, r in ipairs(C.GetGuides()) do if not ref and #C.ReadChapter(r).nodes > 6 then ref = r end end
    assert(GF.Sources.Activate(ref)) RunTimers()
    local theirs = R.list[loaded.gfroute] local places, entries = {}, theirs.entries
    for i, e in ipairs(entries) do
        assert(A.Activate(theirs, e.step.uid))
        places[i] = assert(A.Place()) assert(places[i].guide:find("^R%x+$") and places[i].mark:find("^[%w%+_]+$"), places[i].mark)
        local found = A.FindPlace(places[i]) assert(found and found.isSame and math.abs(found.ahead) <= 1, i .. " " .. found.ahead)
    end
    local all = #A.Outline().quests assert(all > 0)
    local sign, first = places[1].guide, nil
    for _, e in ipairs(entries) do first = first or e.step.accepts[1] end
    assert(first) R.Delete(theirs)
    -- not started here: offered by the journal, and started by following
    now = (now or 0) + 10 GetTime = function() return now end
    assert(A.RefOfPlace(places[1]).sourceId == "journal" and not A.RefOfPlace({ guide = "Rffffffffff", chapter = 1 }))
    DONE[first] = true
    assert(GF.Sources.Activate(ref)) RunTimers()
    local mine = R.list[loaded.gfroute] assert(A.Place().guide == sign and #A.Outline().quests < all)
    local same, near, told = 0, 0, 0
    for i, place in ipairs(places) do
        local found = assert(A.FindPlace(place))
        if found.isSame then same = same + 1 told = told + (found.text and 1 or 0) assert(A.GoTo(place) and A.FindPlace(place).ahead == 0, i) else near = near + 1 end
    end
    print(("  %s: %d steps for one, %d for the other, %d found, %d not"):format(ref.name, #places, #mine.entries, same, near))
    assert(same > 0 and near > 0 and told > 0)
    DONE[first] = nil R.Delete(mine)
    GuideFusionRoutes.tabs, loaded = nil, nil RXPNS.LoadGuide(RXPNS, RXPNS.emptyGuide or { empty = true, steps = {} }) loaded = nil
end

-- the last step is done: the guide closes with a message, the one in the next tab goes on
do
    local C, Fav, W = GF.Sources.Get("journal"), GF.Favorites, GF.MainWindow
    local refs = {} for _, r in ipairs(C.GetGuides()) do if #refs < 2 and #C.ReadChapter(r).nodes > 0 then refs[#refs + 1] = r end end
    local offered = #C.GetGuides()
    assert(T.Open(refs[1])) RunTimers() local first = R.list[loaded.gfroute]
    Fav.Toggle(refs[2])
    assert(T.Open(refs[2])) RunTimers() local second = R.list[loaded.gfroute] assert(first ~= second and #T.List() == 2)
    local frame = RXPNS.RXPFrame RXPNS.RXPFrame = { activeSteps = {} }
    local function last() local g = RXPNS.currentGuide RXPNS.SaveGuideProgress(g, #g.steps) return g.steps[#g.steps] end
    local function toast(i) return GuideFusionToast.lines[i]:GetText() end
    GF.Ending.Look() GF.Ending.Look() assert(R.list[second.id], "closed at the first step")
    local step = last() GF.Ending.Look() GF.Ending.Look() assert(R.list[second.id], "closed before the last step was done")
    step.completed = true
    local beside = { active = true } RXPNS.RXPFrame.activeSteps = { beside }
    GF.Ending.Look() GF.Ending.Look() assert(R.list[second.id], "closed while something is open alongside")
    RXPNS.RXPFrame.activeSteps = { step }
    MOCK_COMBAT = true GF.Ending.Look() GF.Ending.Look() assert(R.list[second.id], "closed in combat") MOCK_COMBAT = nil
    GF.Ending.Look() RunTimers()
    assert(not R.list[second.id] and R.list[first.id] and #T.List() == 1 and loaded.gfroute == first.id, "the other tab does not go on")
    assert(GuideFusionToast:IsShown() and toast(1) == GF.L.GUIDE_DONE and toast(2) == second.name and toast(3):find(first.name, 1, true), toast(3))
    assert(Fav.Has(refs[2]), "the star is lost") Fav.Toggle(refs[2])
    -- the only one: nothing is left open, also in the main window
    if not W.frame:IsShown() then W:Toggle() end W:Open(A.RefOf(first, 1)) RunTimers()
    last().completed = true RXPNS.RXPFrame.activeSteps = {}
    GF.Ending.Look() assert(R.list[first.id]) GF.Ending.Look() RunTimers()
    assert(not R.list[first.id] and #T.List() == 0 and not GF.Sources.GetActive() and not W.ref, "stays open")
    assert(toast(2) == first.name and toast(3) == GF.L.GUIDE_DONE_NOTE and #C.GetGuides() == offered)
    -- an own guide closes as well, but is kept with its star
    local own = assert(D.Build(refs[1].handle.names)) own.origin = nil assert(R.Save(own)) assert(GF.Sources.Activate(A.RefOf(own, 1)))
    RunTimers() T.Sync() local ref = A.RefOf(own, 1) Fav.Toggle(ref)
    last().completed = true GF.Ending.Look() GF.Ending.Look() RunTimers()
    assert(R.list[own.id] and Fav.Has(ref) and not GF.Sources.GetActive() and #T.List() == 0, "an own guide is lost or stays open")
    assert(toast(1) == GF.L.GUIDE_DONE and toast(2) == own.name) Fav.Toggle(ref)
    -- it has a tick now, until it is changed
    assert(GF.Progress.IsCompleted(ref) and GF.Origins.IsCompleted({ refs = { ref } }) and W:GuideRow(ref, "guides").tailIcon == "done")
    own.version = own.version + 1 assert(not GF.Progress.IsCompleted(ref)) own.version = own.version - 1
    assert(GF.Sources.Activate(ref) and not GF.Progress.IsCompleted(ref), "the running one is done") A.Stop()
    -- with a chapter to come it goes on, and guides of other addons are left alone
    assert(GF.Sources.Activate(ref)) last().completed = true RXPNS.currentGuide.next = "x" GF.Ending.Look() GF.Ending.Look() assert(A.Progress() == own.id)
    RXPNS.currentGuide.next, RXPNS.currentGuide.gfroute = nil, nil GF.Ending.Look() GF.Ending.Look() assert(GF.Sources.GetActive(), "closes a foreign guide")
    A.Stop() R.Delete(own) assert(not GuideFusionRoutes.completed[own.id])
    W:Toggle() RXPNS.RXPFrame = frame
    GuideFusionRoutes.tabs, loaded = nil, nil
end

-- guides whose quests are done have a tick: those of the journal by all its quests, others by those they turn in
do
    local C, P, W, Src = GF.Sources.Get("journal"), GF.Progress, GF.MainWindow, GF.Sources
    local function allDone(is) for _, d in pairs(J.DB) do for _, q in ipairs(type(d) == "table" and d.quests or {}) do if type(q) == "table" and q.id then DONE[q.id] = is or nil end end end end
    local marked, counted = 0, 0
    for _, r in ipairs(C.GetGuides()) do local done, total = P.CountOf(r) assert(done == 0, r.name) counted = counted + (total > 0 and 1 or 0) assert(not P.IsCompleted(r), r.name) end
    assert(counted > 5, counted)
    if not W.frame:IsShown() then W:Toggle() end RunTimers() W:ShowCategory("all") RunTimers() RunTimers()
    local function ticks() local n = 0 for _, r in ipairs(W.list.rows) do n = n + (r.tailIcon == "done" and 1 or 0) end return n end
    assert(ticks() == 0 and #P.Uncounted(Src.GetGuides()) == 0, "not all are counted")
    local guide for _, r in ipairs(Src.GetGuides()) do local done, total = P.Of(r) if r.sourceId == "restedxp" and total > 3 then guide = r break end end
    assert(guide) local facts = A.Facts A.Facts = function() local f = facts() f.IsDone = function() return true end return f end
    assert(P.IsCompleted(guide)) A.Facts = facts
    W:ShowGuides() local row = W:GuideRow(guide, "guides") assert(row.tailIcon == "done" and row.note:find(GF.L.COMPLETED, 1, true) and row.color)
    allDone(true)
    for _, r in ipairs(C.GetGuides()) do marked = marked + (P.IsCompleted(r) and 1 or 0) end assert(marked == counted, marked .. " of " .. counted)
    print(("  %d of the journal's guides can be completed"):format(marked))
    allDone(false) W:Toggle()
end

-- a quest that sends to several areas: each has a step of its own, and nothing is left for one that leads to all
do
    local Q = GF.QuestData
    local function stepsOf(route, id)
        local found = {}
        for _, e in ipairs(route.entries) do
            local places, only = {}, {}
            for _, el in ipairs(e.step.raw.elements) do
                if el.tag == "goto" then places[#places + 1] = el elseif el.tag == "complete" and el.questId == id then only[#only + 1] = el.obj end
            end
            if #only > 0 then found[#found + 1] = { places = places, only = only } end
        end
        return found
    end
    if PLAYER.faction == "Alliance" then
        local level = PLAYER.level PLAYER.level = 50
        LOG[1452] = true
        local three = stepsOf(D.Build({ "Sunken Temple" }), 1452) local seen, maps = {}, {}
        assert(#three == 3, #three)
        for _, s in ipairs(three) do assert(#s.only == 1 and #s.places == 1 and not seen[s.only[1]]) seen[s.only[1]] = true maps[s.places[1].zone] = true end
        assert(maps[1444] and maps[1446], "an area is missing")
        local log, plan = C_QuestLog, J.RoutePlan
        -- the same without the help of the journal, one part done already
        J.RoutePlan = function(name) local l = {} for _, s in ipairs(plan(name)) do if not s.id:find("^goto:1452") then l[#l + 1] = s end end return l end
        assert(#stepsOf(D.Build({ "Sunken Temple" }), 1452) == 3)
        C_QuestLog = setmetatable({ GetQuestObjectives = function(id) return id == 1452 and { { finished = true }, {}, {} } or {} end }, { __index = log })
        local two = stepsOf(D.Build({ "Sunken Temple" }), 1452) assert(#two == 2 and two[1].places[1].zone == 1444 and two[2].places[1].zone == 1444)
        -- another count than in the data: the numbers cannot be trusted
        C_QuestLog = setmetatable({ GetQuestObjectives = function() return { {}, {} } end }, { __index = log })
        assert(#stepsOf(D.Build({ "Sunken Temple" }), 1452) == 1)
        C_QuestLog, J.RoutePlan, LOG[1452], PLAYER.level = log, plan, nil, level
        for _, r in ipairs({ unpack((function() local l = {} for _, x in pairs(R.list) do l[#l + 1] = x end return l end)()) }) do R.Delete(r) end
    end
end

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
    local origin = route.origin
    -- the list of all guides has it once, in the place the journal has for it; an own route only is in the own ones
    local W = GF.MainWindow if not W.frame then W:Toggle() RunTimers() W:Toggle() end
    local function count(groups) local n = 0 for _, g in ipairs(groups) do for _, r in ipairs(g.refs) do if R.Of(r) == route then n = n + 1 assert(g.name == GF.L.JOURNAL_GROUP) end end end return n end
    local function titles() W:ShowCategory("all") local n = 0 for _, r in ipairs(W.list.rows) do if r.isSource then n = n + 1 end assert(not r.isSource or r.text ~= GF.L.OWN_ROUTES) end return n end
    assert(count(GF.Origins.Offered()) == 1, "not listed once") local hasOthers = titles() > 0
    route.origin = nil assert(not R.IsForeign(ref), "an own route is not foreign")
    assert(count(GF.Origins.Offered()) == 0) titles()
    W:ShowCategory("own") assert(W.side.rows[3].text == GF.L.FAVORITES and W.side.rows[4].text == GF.L.OWN_ROUTES and W.side.rows[5].isDivider)
    local found for _, r in ipairs(W.list.rows) do assert(not r.isSource) found = found or r.isGroup and r.text == GF.Theme.RouteName(route.name) end assert(found)
    print("   titles above the guides: " .. (hasOthers and "yes" or "only one source")) route.origin = origin W:ShowCategory("recommended")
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
        -- signs on the world map belong to the guide, and the map's scale does not make their tooltip bigger
        local sign = CreateFrame("Button", nil, UIParent) sign.belongsToGuide = true sign:SetScale(3)
        Tip:SetOwner(sign, "ANCHOR_RIGHT") Tip:SetText("Sign") Tip:Show()
        assert(is(ground, Theme.bronze.panel), "a blue tooltip on the map of a bronze guide")
        assert(tipFrame:GetScale() == SW.frame:GetEffectiveScale(), "a bigger tooltip on the map")
        assert(GF.Arrow.frame == nil or GF.Arrow.frame.belongsToGuide)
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

-- A cave under a mountain the walking maps know only in part: the way ends as close as it gets, and whoever is
-- already behind that is not sent out again. Plateaus that need a lift stay without a way on foot.
do
    local function at(map, x, y)
        local wx, wy, instance = GF.Geo.ToWorld(map, x / 100, y / 100)
        return { map = map, wx = wx, wy = wy, instance = instance }
    end
    local function find(from, to)
        local found GF.Router.Find(from, to, function(points) found = points end) RunTimers() return found
    end
    if PLAYER.faction == "Alliance" then
        local egg = at(1425, 57.6, 86.8)
        for _ = 1, 2 do
            local way = assert(find(at(1425, 65, 75), egg), "no way to the ancient egg")
            local left = GF.Journey.Distance(way[#way], egg)
            assert(left < 50, "ends too far away: " .. left)
        end
        assert(#find(at(1425, 57.6, 86), egg) == 1, "sent out of the cave")
        assert(GF.Journey.Distance(find(at(1425, 57.6, 86), at(1425, 65, 75))[1], egg) < 50, "comes out elsewhere")
    else
        assert(find(at(1412, 47, 60), at(1456, 70.2, 33.6)) == nil, "ends below Thunder Bluff")
    end
end
