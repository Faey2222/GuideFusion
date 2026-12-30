local R, P, V, Q, A, G = GF.Routes, GF.Planner, GF.Vault, GF.QuestData, GF.RouteAdapter, GF.Graph
local source = GF.Sources.Get("restedxp")
assert(Q.IsAvailable(), "QuestieDB not loaded")
DONE, READY, LOG = {}, {}, {}
RXPNS.IsOnQuest = function(id) return LOG[id] end
RXPNS.IsQuestTurnedIn = function(id) return DONE[id] end
RXPNS.IsQuestComplete = function(id) return READY[id] end
local loaded
RXPNS.SaveGuideProgress = function(guide, step) RXPCData.guideProgress[guide.key] = { step = step, stepId = guide.steps[step].stepId } end
RXPNS.GetGuideProgress = function(guide) local p = RXPCData.guideProgress[(guide or RXPNS.currentGuide).key] return p and p.step or 1, p and p.stepId end
RXPNS.LoadGuide = function(_, guide) loaded = guide RXPNS.currentGuide = RXPNS.ProcessGuideTable(guide) end

-- cipher against published test values
local function hexOf(text) return (text:gsub(".", function(c) return ("%02x"):format(c:byte()) end)) end
assert(hexOf(GF.Cipher.Sha256("abc")) == "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
assert(hexOf(GF.Cipher.Sha256("")) == "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855")
-- ChaCha8, 256 bit key, all zero (draft-strombergson-chacha-test-vectors, TC1)
assert(hexOf(GF.Cipher.Apply(("\0"):rep(32), ("\0"):rep(32), ("\0"):rep(12)))
    == "3e00ef2f895f40d67f5bb8e81f09a5a12c840ec3ce9a7f3b181be188ef711a1e", hexOf(GF.Cipher.Apply(("\0"):rep(32), ("\0"):rep(32), ("\0"):rep(12))))

-- pick a chain with several chapters
local start
for _, ref in ipairs(source.GetGuides()) do
    if ref.group:find("Dungeon Guide") and source.GetNext(ref) and (not start or ref.handle.name < start.handle.name) then start = ref end
end
local route
R.Create(start, function() end, function(r, err) route = assert(r, err) end)
RunTimers()
print(("  '%s': %d chapters, %d of %d steps, %d quests left out"):format(route.name, #route.chapterNames, #route.entries, #route.steps, #route.dropped))
assert(#route.chapterNames > 1 and #route.entries > 0 and #route.entries < #route.steps)

local function check(r, what, passed)
    -- order, labels, every kept quest complete with its prerequisites
    local seen, accepted, lastChapter, index, uids = {}, {}, 0, {}, {}
    local out = {}
    for _, d in ipairs(r.dropped) do out[d.id] = d.reason end
    for i, e in ipairs(r.entries) do
        assert(e.step.chapter >= lastChapter, what .. ": chapters mixed") lastChapter = e.step.chapter
        assert(not uids[e.step.uid], what .. ": step twice") uids[e.step.uid] = true
        for _, id in ipairs(e.step.accepts) do
            if not (e.without and e.without[id]) then
                assert(i <= (passed or 0) or not out[id], what .. ": dropped quest accepted")
                for _, group in ipairs(Q.Prerequisites(id)) do
                    for _, needed in ipairs(group) do
                        assert(#group > 1 or out[needed] ~= "grey" and out[needed] ~= "green",
                            ("%s: %d needs dropped %d"):format(what, id, needed))
                    end
                end
            end
        end
    end
    -- own quests: prerequisites are turned in before, every accepted quest is turned in later
    local turnin = {}
    for i, e in ipairs(r.entries) do
        for _, id in ipairs(e.step.turnins) do if not (e.without and e.without[id]) then turnin[id] = i end end
    end
    for i, e in ipairs(r.entries) do
        for _, id in ipairs(e.step.own and e.step.accepts or {}) do
            assert(DONE[id] or turnin[id] and turnin[id] > i, what .. ": own quest never turned in " .. id)
            for _, group in ipairs(Q.Prerequisites(id)) do
                local isMet = i <= (passed or 0)
                for _, needed in ipairs(group) do isMet = isMet or DONE[needed] or turnin[needed] and turnin[needed] < i end
                assert(isMet, ("%s: own quest %d comes before its prerequisite"):format(what, id))
            end
        end
    end
    local chapters = A.Preview(r)
    assert(#chapters > 0)
    local journey = GF.Journey.Build(chapters, GF.Geo.MapName)
    assert(#journey.nodes > 0)
    return journey
end
check(route, "fresh")

-- cut levels
local counts = {}
for _, cut in ipairs({ "none", "grey", "green" }) do
    route.options.cut = cut
    R.Replan(route)
    check(route, cut)
    counts[#counts + 1] = #route.dropped
end
assert( counts[2] <= counts[3] and counts[3] > 0, table.concat(counts, "/"))
print("  left out with none/grey/green: " .. table.concat(counts, "/"))

-- keep one by hand, leave one out by hand
local grey = route.dropped[1].id
R.AddQuest(route, grey)
assert(R.QuestsIn(route)[grey], "kept quest is missing")
local victim for id in pairs(R.QuestsIn(route)) do if id ~= grey then victim = id break end end
R.RemoveQuest(route, victim)
assert(not R.QuestsIn(route)[victim])
check(route, "by hand")
route.options.cut = "grey"

-- own quest with prerequisites
RunTimers()
local ready Q.Prepare(function() ready = true end) RunTimers() assert(ready)
local inside, own = R.QuestsIn(route), nil
local known = {} for _, s in ipairs(route.steps) do for _, id in ipairs(s.accepts) do known[id] = true end end
local query = PLAYER.faction == "Horde" and "the" or "the"
local results = Q.Search(query, function(id) return not known[id] end)
assert(#results > 5, "search finds nothing")
local tried = 0
for _, id in ipairs(results) do
    local place = Q.Start(id)
    if place and place.map and #Q.Prerequisites(id) > 0 then
        local before = #route.entries
        R.AddQuest(route, id)
        check(route, "own quest " .. id)
        assert(R.QuestsIn(route)[id], "own quest missing")
        local order = {}
        for i, e in ipairs(route.entries) do
            if e.step.own and e.step.own:find("quest") then
                for _, kind in ipairs({ "accepts", "completes", "turnins" }) do
                    for _, quest in ipairs(e.step[kind]) do order[#order + 1] = kind:sub(1, 1) .. quest end
                end
            end
        end
        print(("  own quest %d %s (level %s): %s"):format(id, Q.Name(id), tostring(Q.Level(id)), table.concat(order, " ")))
        assert(("," .. table.concat(order, ",") .. ","):find(",t" .. id .. ",", 1, true))
        own = id tried = tried + 1
        if tried == 3 then break end
    end
end
assert(own)

-- dungeons: from the guide and own ones
for _, tag in ipairs(R.GuideDungeons(route)) do
    route.options.dungeons[tag] = true
    R.Replan(route)
    check(route, tag)
end
local others = R.OtherDungeons(route)
for _, d in ipairs(others) do print(("  dungeon on offer: %s, level %d, %d quests"):format(d.name, d.level, #d.quests)) end
if #others == 0 then
    for _, d in ipairs(Q.Dungeons()) do if d.level > 20 and d.level < 32 then others[1] = d print("  none on offer, taking " .. d.name) break end end
end
R.SetDungeon(route, others[1].area, true)
local journey = check(route, "own dungeon")
local visits = false
for _, s in ipairs(journey.stations) do visits = visits or s.kind == "dungeon" and s.title:find(others[1].name:gsub("[|<>]", " "), 1, true) end
assert(visits, "own dungeon is no station")
for i, e in ipairs(route.entries) do
    if e.step.own == "dungeon" .. others[1].area then
        local t = {} for _, k in ipairs({ "accepts", "completes", "turnins" }) do for _, q in ipairs(e.step[k]) do t[#t + 1] = k:sub(1, 1) .. q end end
        print(("    step %d/%d %s %s"):format(i, #route.entries, e.step.raw.gfdungeon and "ENTER" or "", table.concat(t, " ")))
    end
end

-- start, store, come back
assert(R.Start(route))
assert(loaded and loaded.gfroute == route.id and #RXPNS.currentGuide.steps == #loaded.steps, "RestedXP filters the route again")
assert(source.GetActive().group:find("GuideFusion"))
local record = GuideFusionRoutes.list[route.id].data
print(("  stored: %d KB"):format(#record / 1024))
for _, plain in ipairs({ "accept", "Barrens", "steps" }) do assert(not record:find(plain, 1, true)) end
local t0 = PY_CLOCK()
local back, problem = R.Load(route.id)
print(("  opened in %.0f ms (outside the game, slow bit operations)"):format(PY_CLOCK() - t0))
assert(back, problem)
assert(#back.entries == #route.entries and #back.steps == #route.steps)
assert(#back.omitted == #route.omitted and #back.omitted > 0)
local isStep = {} for _, s in ipairs(back.steps) do isStep[s] = true end
for i, o in ipairs(back.omitted) do
    assert(isStep[o.step] and o.reason == route.omitted[i].reason, "stored twice or changed")
end
local function plain(raw) return G.Write({ raw.elements and #raw.elements, raw.label, raw.elements and raw.elements[1] and raw.elements[1].text }) end
for i, e in ipairs(back.entries) do
    assert(e.step.uid == route.entries[i].step.uid and plain(e.step.raw) == plain(route.entries[i].step.raw))
    for _, element in ipairs(e.step.raw.elements) do assert(element.step == e.step.raw, "element lost its step") end
end
MOCK_ACCOUNT = "Other#1"
local none, why = R.Load(route.id)
assert(none == nil and why == "account")
MOCK_ACCOUNT = false
none, why = R.Load(route.id)
assert(none == nil and why == "offline")
assert(R.Save(route) == false and GuideFusionRoutes.list[route.id].data == record)
MOCK_ACCOUNT = "Tester#1234"

-- progress survives a level up: walk on, finish quests, adapt
local middle = math.floor(#RXPNS.currentGuide.steps / 2)
RXPNS.SaveGuideProgress(RXPNS.currentGuide, middle)
local _, uid, chapter = A.Progress()
local prefix = {}
for i, e in ipairs(route.entries) do
    prefix[i] = e.step.uid
    if e.step.uid == uid then break end
    for _, id in ipairs(e.step.turnins) do DONE[id] = true end
end
PLAYER.level = PLAYER.level + 4
R.OnEvent("PLAYER_LEVEL_UP") RunTimers()
local activeId, after = A.Progress()
assert(activeId == route.id and after == uid, "progress lost by adapting")
for i, id in ipairs(prefix) do assert(route.entries[i].step.uid == id, "passed steps changed") end
check(route, "adapted", #prefix)
do -- every step is still in the route or left out, never both or twice, also behind the character
    local seen = {}
    for _, e in ipairs(route.entries) do seen[e.step.uid] = true end
    for _, o in ipairs(route.omitted) do assert(not seen[o.step.uid], "left out twice") seen[o.step.uid] = true end
    for _, s in ipairs(route.steps) do assert(seen[s.uid], "lost behind the character") end
end
print(("  after 4 levels: %d steps, still at step %d"):format(#route.entries, #prefix))

-- a new session without the original guides
R.OnEvent("PLAYER_LOGIN") RunTimers()
route = R.list[route.id]
R.OnEvent("PLAYER_LOGOUT")
assert(GuideFusionRoutes.active == route.id and GuideFusionRoutes.uid == uid)
assert(R.Of(source.GetActive()) == route)

-- the client forgets everything, only the saved variables stay
A.Unregister(route)
assert(not RXPNS.guideList["GuideFusion: " .. route.name])
RXPNS.currentGuide = nil
R.list = {}
R.OnEvent("PLAYER_LOGIN") RunTimers()
assert(R.list[route.id] == nil, "restored twice")
R.list[route.id] = R.Load(route.id)
A.Register(R.list[route.id])
assert(A.Activate(R.list[route.id], uid) and select(2, A.Progress()) == uid, "progress lost after login")
route = R.list[route.id]
R.Delete(route)
assert(next(GuideFusionRoutes.list) == nil and not R.Of(source.GetActive() or { group = "" }))
print("own routes: ok")

-- the window: finder, editor, search, save, delete
local window = GF.MainWindow
GuideFusionDB = {}
GuideFusion_Toggle()
if not window.frame:IsShown() then window.frame:Show() end
RunTimers()
local function rowNamed(text)
    for _, row in ipairs(window.list.rows) do if row.text == text then return row end end
    local names = {} for _, row in ipairs(window.list.rows) do names[#names + 1] = row.text end
    error("no row '" .. text .. "' in: " .. table.concat(names, " | "):sub(1, 900))
end
local LL = GF.L
window:ShowGuides()
for _, row in ipairs(window.side.rows) do if row.text == LL.CATEGORY_recommended then row.onClick() break end end
RunTimers() assert(window.mode == "guides" and window.wishTabs.frame:IsShown())
for _, wish in ipairs({ "no", "yes", "any" }) do
    window.wishTabs.buttons[wish]:Click()
    assert(window.wish == wish)
    local advice = GF.Advisor.Recommend(source.GetGuides(), PLAYER.level, wish)
    for _, a in ipairs(advice) do
        assert(a.low <= PLAYER.level + 2 and a.high >= PLAYER.level and GF.Advisor.Reach(a.ref) >= a.high)
        assert(wish == "any" or a.hasDungeons == (wish == "yes"))
        if wish == "any" then print(("  recommended, level %d: %s, %d to %d, %d of %d quests"):format(PLAYER.level, a.ref.name, a.low, GF.Advisor.Reach(a.ref), a.done, a.total)) end
    end
end
-- what is done already is not recommended any more, half of it puts a guide further back
local best = GF.Advisor.Recommend(source.GetGuides(), PLAYER.level)[1]
if best then
local ids = source.ReadChapter(best.ref).questIds assert(#ids == best.total and best.done == 0)
for i = 1, math.ceil(#ids / 2) do DONE[ids[i]] = true end
local function find() for _, a in ipairs((GF.Advisor.Recommend(source.GetGuides(), PLAYER.level))) do if a.ref.name == best.ref.name then return a end end end
assert(find() and find().done == math.ceil(#ids / 2))
window:ShowCategory("recommended") RunTimers()
for _, id in ipairs(ids) do DONE[id] = true end
local _, finished = GF.Advisor.Recommend(source.GetGuides(), PLAYER.level) assert(not find() and finished > 0, "finished guide recommended")
window:ShowGuides() for _, row in ipairs(window.list.rows) do assert(row.text ~= best.ref.name or row.isRunning) end
assert(window.list.rows[#window.list.rows].isHint, "nothing said about guides left out")
for _, id in ipairs(ids) do DONE[id] = nil end
end
-- levels from the quests where the name tells none
local measured = 0
for _, ref in ipairs(source.GetGuides()) do
    local name, range = GF.Theme.GuideName(ref.name, ref)
    if not GF.DungeonIndex.NamesLevels(ref.name) then
        local info = GF.DungeonIndex.Get(ref)
        assert((range ~= nil) == (info ~= nil and info.low ~= nil) and name == ref.name)
        print(("  levels of '%s': %s, %d quests"):format(ref.name, tostring(range), #(source.ReadChapter(ref) or { questIds = {} }).questIds))
        if range then measured = measured + 1 assert(info.low <= info.high and info.high <= 63) end
    end
end
-- the running guide is the same one as in the list, so the step window knows its levels too
do
    local before, seen = RXPNS.currentGuide, 0
    for _, ref in ipairs(source.GetGuides()) do
        local _, range = GF.Theme.GuideName(ref.name, ref)
        RXPNS.currentGuide = RXPNS.guides[ref.handle.group .. "||" .. ref.handle.name]
        local active = source.GetActive()
        assert(active.id == ref.id and active.revision == ref.revision, "running guide not recognised: " .. ref.name)
        local _, shown = GF.Theme.GuideName(active.name, active) assert(shown == range)
        if range and not GF.DungeonIndex.NamesLevels(ref.name) then seen = seen + 1 end
    end
    assert(seen > 0) RXPNS.currentGuide = before
end
assert(#GF.DungeonIndex.Pending(source.GetGuides()) == 0, "would be read again and again") print("  measured: " .. measured)
window:Open(start) RunTimers()
assert(window.adaptButton:IsShown() and window.journey)
window:AdaptGuide() RunTimers()
assert(window.mode == "route" and window.panel.route and window.journey, "editor did not open")
rowNamed(LL.CUT_green).onClick()
assert(window.panel.route.options.cut == "green")
-- what is left out: every step of the guide is in the route or listed with its reason
do
    local panel = window.panel local route, seen = panel.route, {}
    for _, e in ipairs(route.entries) do seen[e.step.uid] = "in" end
    for _, o in ipairs(route.omitted) do
        assert(not seen[o.step.uid], "in the route and left out") seen[o.step.uid] = o.reason
        for _, key in ipairs({ "REASON_", "GROUP_" }) do local t = LL[key .. o.reason] assert(t and t ~= key .. o.reason, o.reason) end
    end
    for _, s in ipairs(route.steps) do assert(seen[s.uid], "lost without a reason") end
    assert(panel.tabs.frame:IsShown() and panel.frame:IsShown() and panel.tabs.buttons.omitted.label:GetText():find(tostring(#route.omitted)))
    panel.tabs.buttons.omitted:Click()
    assert(window.list.view == "omitted" and not panel.frame:IsShown())
    local steps, open = 0, 0
    for _, row in ipairs(window.list.rows) do if row.isGroup then steps = steps + tonumber(row.tail) if row.isOpen then open = open + 1 end end assert(not row.text:find("::%d")) end
    assert(steps >= #route.omitted and open == 1)
    window.list.rows[1].onClick() for _, row in ipairs(window.list.rows) do assert(row.isGroup) end
    for i = #window.list.rows, 1, -1 do window.list.rows[i].onClick() end
    assert(#window.list.rows > #route.omitted)
end
local droppedRow
for _, row in ipairs(window.list.rows) do if row.note and row.note:find(LL.CLICK_KEEP, 1, true) then droppedRow = row break end end
local droppedCount = #window.panel.route.dropped
droppedRow.onClick()
assert(#window.panel.route.dropped < droppedCount, "kept quest is still left out")
window.panel.tabs.buttons.change:Click()
window.panel.query = "the" window:ShowRoute()
local added
for _, row in ipairs(window.list.rows) do if row.note == LL.CLICK_ADD then added = row break end end
added.onClick()
window.panel.query = "" window:ShowRoute()
assert(not GuideFusionRoutes.list[window.panel.route.id], "draft was stored")
local id = window.panel.route.id
window:StartRoute() RunTimers()
assert(GuideFusionRoutes.list[id] and not window.panel.route and window.mode == "stations")
assert(R.Of(window.ref) == R.list[id] and window:IsActiveRef())
-- leaving the editor discards changes
window:AdaptGuide()
local quests = #R.list[id].entries
rowNamed(LL.CUT_none).onClick()
window:LeaveRoute("dungeons") RunTimers()
assert(window.mode == "dungeons" and #R.list[id].entries == quests and R.list[id].options.cut == "green")
window:AdaptGuide()
local now = 100
GetTime = function() return now end
local After = C_Timer.After
C_Timer.After = function(seconds, f) if seconds < 5 then After(seconds, f) end end
rowNamed(LL.ROUTE_DELETE).onClick()
rowNamed(LL.ROUTE_DELETE_SURE).onClick()
assert(R.list[id], "a double click deletes")
now = now + 1
rowNamed(LL.ROUTE_DELETE_SURE).onClick() RunTimers()
C_Timer.After = After
assert(not R.list[id] and not GuideFusionRoutes.list[id] and window.mode == "guides" and not window.ref)
print("finder, editor: ok")

-- adapting: every change shows its place, can be undone and is not lost by accident
window:Open(start) RunTimers()
window:AdaptGuide() RunTimers()
local panel = window.panel
assert(window.backButton:IsShown() and window.editTitle:IsShown() and not window.scopeTabs.frame:IsShown())
local entries, routeBefore = #panel.route.entries, panel.route
rowNamed(LL.CUT_none).onClick() RunTimers()
assert(panel.route.options.cut == "none" and #panel.route.entries > entries and panel.isDirty)
assert(GuideFusionToast:IsShown() and GuideFusionToast.lines[3]:GetText():find(LL.CUT_none, 1, true))
assert(window.time > 0 or window.goal, "place lost")
GuideFusionToast.button:Click()
assert(panel.route.options.cut == "grey" and #panel.route.entries == entries, "undo failed")
-- search: found quests apart from those in the route, a clear way out
panel.box:SetText("the") panel.box.scripts.OnTextChanged(panel.box)
assert(window.list.view == "search" and window.list.offset == 0)
rowNamed(LL.ADD_QUEST)
local add for _, row in ipairs(window.list.rows) do if row.note == LL.CLICK_ADD then add = row break end end
add.onClick() RunTimers()
local wanted = R.Wanted(panel.route)
assert(#wanted == 1 and #panel.route.entries >= entries)
local newNode = window.goal and window.journey.nodes[window.goal]
assert(newNode and tContains(R.QuestsAt(panel.route, { [newNode.uid] = true }), wanted[1])
    or #panel.route.entries > entries, "does not go to the new quest")
panel.box:SetText("") panel.box.scripts.OnTextChanged(panel.box)
rowNamed(LL.OWN_QUESTS)
-- taking a quest out from the map and from the card
local victim
for i, node in ipairs(window.journey.nodes) do
    if node.kind == "accept" and #R.QuestsAt(panel.route, { [node.uid] = true }) == 1 then victim = i break end
end
window:SeekToNode(victim)
local quest = R.QuestsAt(panel.route, { [window.journey.nodes[victim].uid] = true })[1]
window.canvas.onNodeMenu({ window.journey.nodes[victim] })
assert(window.menu.shade:IsShown() and #window.menu.rows == 2)
window.menu.buttons[2]:Click() RunTimers()
assert(not window.menu.shade:IsShown() and not R.QuestsIn(panel.route)[quest], "quest is still there")
GuideFusionToast.button:Click()
assert(R.QuestsIn(panel.route)[quest])
window:SeekToNode(victim) assert(window.removeButton:IsShown() and not window.adaptButton:IsShown()) window.removeButton:Click() RunTimers()
assert(not R.QuestsIn(panel.route)[quest], "button in the card does nothing")
-- back asks first
assert(GF.MainWindow.backButton:IsShown()) GF.MainWindow.backButton:Click() GF.MainWindow.backButton:Click()
assert(panel.route, "a double click throws the changes away")
rowNamed(LL.DISCARD_QUESTION) rowNamed(LL.KEEP_EDITING).onClick()
assert(panel.route) rowNamed(LL.CUT_grey)
-- nothing left: the button is off, the route is not stored, reopening keeps the editor
local full = panel.route.entries
panel.route.entries = {}
window:PreviewRoute()
assert(window.startButton.style == "off")
local ok, err = R.Start(panel.route)
assert(not ok and err == LL.ROUTE_EMPTY and not GuideFusionRoutes.list[panel.route.id])
window.frame:Hide() window.frame:Show()
assert(panel.route and window.mode == "route" and window.canvas.message.text == LL.ROUTE_EMPTY)
panel.route.entries = full
window:PreviewRoute()
-- combat blocks the button
local events = window.frame.scripts.OnEvent
events(window.frame, "PLAYER_REGEN_DISABLED") assert(window.startButton.style == "off")
events(window.frame, "PLAYER_REGEN_ENABLED") assert(window.startButton.style == "primary")
-- saved routes stand on top and have a menu
local saved = panel.route.id
window:StartRoute() RunTimers()
assert(R.list[saved] and window.running:IsShown() and not window.startButton:IsShown())
window:ShowCategory("all") for _, r in ipairs(window.list.rows) do assert(r.text ~= R.list[saved].name) end window:ShowCategory("own")
local own = rowNamed(R.list[saved].name)
own.action.onClick() assert(window.menu.rows[1].text == LL.ROUTE_DELETE_SURE and R.list[saved])
-- the quick menu offers it as well, and shows old names in the new way
do
    local mine for _, r in ipairs(GF.GuideMenu.Rows()) do if r.text == LL.OWN_ROUTES then mine = r.submenu() end end
    local deletes for _, r in ipairs(mine) do if r.submenu and r.text == R.list[saved].name then local s = r.submenu() deletes = s[#s] end end
    assert(deletes.text == LL.GUIDE_DELETE and #deletes.submenu() == 3)
    assert(GF.Theme.RouteName("Idealer Guide 25-60 2") == LL.CATEGORY_ideal .. " 25-60 2" and GF.Theme.SeriesName("GuideFusion: Idealer Guide 25-60"):find(LL.CATEGORY_ideal, 1, true) and GF.Theme.RouteName("Durotar") == "Durotar")
end
own.onRightClick()
assert(#window.menu.rows == 2)
window.menu.buttons[2]:Click()
assert(#window.menu.child.rows == 3 and window.menu.child.rows[2].text == LL.DELETE_ACTIVE and R.list[saved])
window.menu.child.buttons[3]:Click() RunTimers()
assert(not R.list[saved] and window.mode == "guides")
print("editing, undo, removing, own routes: ok")

-- nearest services from the real QuestieDB
do
    local Services = GF.Services
    local from = GF.Geo.NewTarget(PLAYER.faction == "Horde" and 1413 or 1436, 0.5, 0.5, "here")
    local began = debugprofilestop()
    for _, key in ipairs(Services.List()) do
        local found, isDone
        Services.Find(key, from, function(node) found, isDone = node, true end) RunTimers()
        assert(isDone, key)
        assert(found or key == "stable", key .. " not found")
        print(("  nearest %-8s %-28s %-24s map %s, %d yd"):format(key, found.title, found.text or "", found.map,
            GF.Journey.Distance(from, found)))
        assert(found.wx and found.kind == "target")
    end
    print(("  services: %.0f ms"):format(debugprofilestop() - began))
end
