-- Two players make one guide: PLAYER plays both, one after the other, each with own quests and guides.
local GF2, P, W, R, A, Re, I, source = GF, nil, nil, nil, nil, nil, nil, nil
local now = 1000 GetTime = function() return now end
-- Time goes on while the timers run, or a full queue would never empty.
function RunTimers()
    for _ = 1, 20000 do
        local batch = TIMERS TIMERS = {}
        if #batch == 0 then return end
        now = now + 0.2 for _, f in ipairs(batch) do f() end
    end
    error("timers without an end")
end
RXPNS.SaveGuideProgress = function(guide, step) RXPCData.guideProgress[guide.key] = { step = step, stepId = guide.steps[step].stepId } end
RXPNS.GetGuideProgress = function(guide) local p = RXPCData.guideProgress[(guide or RXPNS.currentGuide).key] return p and p.step or 1, p and p.stepId end
RXPNS.LoadGuide = function(_, guide) RXPNS.currentGuide = RXPNS.ProcessGuideTable(guide) end
function UnitXP() return 0 end
function UnitXPMax() return GF.Composer.Needed(PLAYER.level) end
DONE, LOG = {}, {}
RXPNS.IsOnQuest = function(id) return LOG[id] end
RXPNS.IsQuestTurnedIn = function(id) return DONE[id] end
RXPNS.IsQuestComplete = function() return false end

local CLASS_IDS, RACE_IDS = { WARRIOR = 1, SHAMAN = 7, WARLOCK = 9 }, { Orc = 2, Tauren = 6 }
local ann = { name = "Ann", surname = "Thorn", faction = "Horde", race = "Orc", class = "WARRIOR", level = 17, done = {}, log = {}, hidden = {} }
local bob = { name = "Bob", surname = "Vale", faction = "Horde", race = "Tauren", class = "SHAMAN", level = 15, done = {}, log = {}, hidden = {} }
local me, other
function UnitClass(unit) local p = unit == "party1" and other or me return p.class, p.class, CLASS_IDS[p.class] end
function UnitRace(unit) local p = unit == "party1" and other or me return p.race, p.race, RACE_IDS[p.race] end
function UnitLevel(unit) return (unit == "party1" and other or me).level end
-- as in WoW Forever: no realm, the surname where other versions give it
function UnitName(unit) local p = unit == "party1" and other or me return p.name, p.surname end
function UnitGUID(unit) return "Player-" .. (unit == "party1" and other or me).name end
function UnitExists(unit) return unit == "player" or unit == "party1" and IsInGroup() end
function UnitIsConnected() return true end
function GetNormalizedRealmName() return "" end
local inGroup = true
function IsInGroup(category) return category == nil and inGroup end
function GetNumGroupMembers() return inGroup and 2 or 0 end

-- whatever goes out, to be delivered to the other one
local wire, bytes, longest = {}, 0, 0
local refuse = 0
C_ChatInfo = { RegisterAddonMessagePrefix = function() return 0 end, SendAddonMessage = function(prefix, text, channel)
    assert(channel == "PARTY" and #prefix <= 16 and #text <= 255 and not text:find("%z"), "bad message")
    if refuse > 0 then refuse = refuse - 1 return 3 end
    wire[#wire + 1] = { from = me.name .. " " .. me.surname, text = text } bytes, longest = bytes + #text, math.max(longest, #text) return 0
end }
local all
ann.gf, bob.gf = GF1, GF2
for _, p in ipairs({ ann, bob }) do
    local its = p.gf.Sources.Get("restedxp") local own = its.GetGuides all = all or own
    its.GetGuides = function() local list = {} for _, ref in ipairs(own()) do if not p.hidden[ref.name] then list[#list + 1] = ref end end return list end
    p.timers, p.db = {}, {}
end
local function be(who)
    if me then me.guide, me.timers, me.db, me.progress = RXPNS.currentGuide, TIMERS, GuideFusionRoutes, RXPCData.guideProgress end
    me, other = who, who == ann and bob or ann
    GF = me.gf P, W, R, A, Re, I = GF.Party, GF.Wire, GF.Routes, GF.RouteAdapter, GF.Recipe, GF.Ideal source = GF.Sources.Get("restedxp")
    PLAYER.class, PLAYER.race, PLAYER.level = me.class, me.race, me.level
    DONE, LOG = me.done, me.log
    RXPNS.currentGuide, TIMERS, GuideFusionRoutes, RXPCData.guideProgress = me.guide, me.timers, me.db, me.progress or {}
    for _, route in pairs(R.list) do A.Register(route) end
end
--- Lets the timers run and hands over the messages, until all is quiet.
local function talk()
    local speaker, quiet = me, 0
    for _ = 1, 60 do
        now = now + 3 be(other) RunTimers()
        local mail = wire wire = {}
        quiet = #mail == 0 and quiet + 1 or 0
        if quiet > 3 then be(speaker) return end
        local turn = me
        for _, m in ipairs(mail) do be(m.from:find("^Ann") and bob or ann) W.Receive(m.from, m.text) end be(turn)
    end
    error("never quiet")
end

be(ann) P.ReadRoster() be(bob) P.ReadRoster()
be(ann) assert(#P.members == 1 and P.members[1].shown == "Bob" and not P.members[1].hasAddon and P.Team() == nil and P.LowestLevel() == 15)
do -- whatever form the game gives a sender's name
    local bobs = P.members[1] assert(bobs.name == "Bob Vale")
    for _, sender in ipairs({ "Bob Vale", "Bob Vale-Somewhere", "Bob", "Bob-Vale", "Bob-Somewhere" }) do assert(P.MemberOf(sender) == bobs, sender) end
    for _, sender in ipairs({ "Ann Thorn", "Ann", "Eve Moor", "" }) do assert(P.MemberOf(sender) == nil, sender) end
    -- two with the same first name are only told apart by the surname
    P.members[2] = { name = "Bob Moor", shown = "Bob" }
    assert(P.MemberOf("Bob Moor") == P.members[2] and P.MemberOf("Bob Vale") == bobs and P.MemberOf("Bob") == nil)
    P.members[2] = nil
    -- a namesake of the player is not taken for the player
    bobs.name, bobs.shown = "Ann Moor", "Ann"
    assert(P.MemberOf("Ann Moor") == bobs and P.MemberOf("Ann Thorn") == nil and P.MemberOf("Ann") == nil)
    bobs.name, bobs.shown = "Bob Vale", "Bob"
end
do -- a greeting got lost: it is repeated, but not forever
    now = now + 11 P.GreetAgain() RunTimers() assert(#wire == 1 and wire[1].text:find("^H"))
    P.GreetAgain() RunTimers() assert(#wire == 1)
    for _ = 1, 50 do now = now + 400 P.GreetAgain() RunTimers() end
    assert(#wire == 5, #wire) wire = {}
end
P.OnEvent("PLAYER_ENTERING_WORLD") talk()
be(bob) assert(P.members[1].hasAddon and P.members[1].hasData and P.members[1].level == 17) talk()
be(ann) assert(P.members[1].hasAddon)

-- comparing: one of Ann's guides is unknown to Bob
local barrens for _, ref in ipairs(all()) do if ref.name:find("Barrens") and not barrens then barrens = ref end end
bob.hidden[barrens.name] = true
for i, id in ipairs(GF.QuestData.AllIds()) do if i % 9 == 0 then ann.done[id] = true end if i % 7 == 0 then bob.done[id] = true end end
P.Ask(true) talk() be(bob) talk() be(ann)
local team = assert(P.Team()) assert(team.level == 15 and not team.Allows(barrens) and P.CommonWith(P.members[1]) > 0)
do
    local both, one = 0, 0
    for _, id in ipairs(GF.QuestData.AllIds()) do
        assert(team.facts.IsDone(id) == (ann.done[id] == true and bob.done[id] == true))
        both, one = both + (team.facts.IsDone(id) and 1 or 0), one + (ann.done[id] and 1 or 0)
    end
    assert(both > 5 and both < one)
end

---@return table route
local function make(wish)
    local route wish.team = P.Team()
    I.Create(wish, function() end, function(r, err) route = assert(r, err) end) RunTimers() return route
end
bytes = 0
local route = make({ target = 26, dungeons = {}, guides = true, isParty = true, groupQuests = true })
assert(route.share and route.name:find("15") and #route.recipe == #route.chapterNames)
-- nothing of a guide Bob does not have, and only quests both may do
local banned = A.Print(barrens)
for _, c in ipairs(route.recipe) do assert(c.guide ~= banned) for _, t in ipairs(c.tasks or {}) do assert(t.guide ~= banned)
    for _, q in ipairs(t.quests) do assert(GF.QuestData.Suits(q.id, 7, 6) and GF.QuestData.Suits(q.id, 1, 2)) end end end
local text = assert(Re.Write(route))
do -- the recipe holds numbers only
    local plain = text:gsub("grey", ""):gsub("%x+", "") assert(not plain:find("%a%a"), plain:match("%a%a+"))
    local read, prints = Re.Read(text) assert(read and #read.chapters == #route.recipe and Re.Missing(prints) == 0)
    -- nonsense is refused, never an error
    for _, bad in ipairs({ "", "x", text:sub(1, 80), text:gsub("@", "#"), text .. "\nboo", ("9"):rep(300), (text:gsub("g;1", "g;99")) }) do
        local ok, result = pcall(Re.Read, bad) assert(ok and result == nil, "accepted nonsense") end
end
do local ok, err = R.Start(route) assert(ok, err) end
assert(P.Share(route)) refuse = 5 talk()
print(("  recipe: %d chapters, %d steps, %d bytes sent for everything"):format(#route.recipe, #route.steps, bytes))

be(bob) assert(P.offer and not P.offer.problem and P.offer.recipe.share == route.share and P.offer.from.shown == "Ann")
local made P.Accept(function(done, total) assert(done <= total) end, function(r, err) made = assert(r, err) end) RunTimers()
assert(made and R.list[made.id] == made and A.Progress() == made.id and #made.chapterNames == #route.chapterNames)
do -- the same quests in the same chapters, apart from what each has done
    local function quests(r) local t = {} for _, s in ipairs(r.steps) do for _, id in ipairs(s.accepts) do t[s.chapter .. ":" .. id] = true end end return t end
    local a, b, same, differ = quests(route), quests(made), 0, 0
    for k in pairs(a) do if b[k] then same = same + 1 else differ = differ + 1 end end
    print(("  %d steps for Bob, %d quests in common, %d only for one class"):format(#made.steps, same, differ))
    assert(same > 40 and differ < same / 5)
    for i, name in ipairs(route.chapterNames) do assert(made.chapterNames[i] == name) end
end
talk()
be(ann) assert(P.members[1].answer.state == "yes")

-- where they are, seen by the other one
local function goTo(r, i) assert(A.Activate(r, r.entries[i].step.uid)) end
local shared for i, e in ipairs(route.entries) do for k, f in ipairs(made.entries) do
    if i > 20 and not shared and e.step.chapter == f.step.chapter and e.step.line == f.step.line and not e.step.own then shared = { i, k } end end end
assert(shared, "no step in common") goTo(route, shared[1])
be(bob) goTo(made, shared[2]) P.Tell() talk()
be(ann) local seen = A.FindPlace(P.members[1].place) assert(seen and seen.ahead == 0 and seen.text, "not at the same step")
goTo(route, shared[1] + 3) assert(A.FindPlace(P.members[1].place).ahead == -3) goTo(route, shared[1] - 2) assert(A.FindPlace(P.members[1].place).ahead == 2)
P.Tell() talk() be(bob) assert(A.FindPlace(P.members[1].place).ahead < 0)
-- the normal guide both have: the same line, whatever the class
local common for _, ref in ipairs(source.GetGuides()) do if not R.Of(ref) and ref.name:find("^%d") and A.Print(ref) then common = common or ref end end
be(ann) assert(source.Activate(common)) RXPNS.SaveGuideProgress(RXPNS.currentGuide, 12) P.Tell() talk()
be(bob) assert(A.FindPlace(P.members[1].place) == nil) assert(source.Activate(common)) RXPNS.SaveGuideProgress(RXPNS.currentGuide, 5)
local found = A.FindPlace(P.members[1].place) assert(found and found.ahead > 0 and found.ahead < 12, "no place in a normal guide")

-- a change by Ann reaches Bob, who keeps his place
goTo(made, shared[2]) local id, uid = A.Progress()
be(ann) local copy = R.Copy(route) local drop for _, e in ipairs(route.entries) do for _, q in ipairs(e.step.accepts) do if e.step.chapter > made.steps[1].chapter + 1 then drop = drop or q end end end
R.RemoveQuest(copy, drop) assert(R.Start(copy)) assert(P.Share(copy)) talk()
be(bob) assert(P.offer.isUpdate) made = nil P.Accept(function() end, function(r, err) made = assert(r, err) end) RunTimers()
local count = 0 for _ in pairs(R.list) do count = count + 1 end
local id2, uid2 = A.Progress() assert(count == 1 and id2 == id and uid2 == uid, "lost the place") assert(not R.QuestsIn(made)[drop])
-- stored and read back like every other route
assert(R.Load(made.id).share == route.share)

-- without the guides, or declined
talk() be(ann) P.Share(copy) bob.hidden[common.name] = true for _, ref in ipairs(all()) do bob.hidden[ref.name] = true end talk()
be(bob) local hasGuides = false for _, c in ipairs(copy.recipe) do hasGuides = hasGuides or c.guide ~= nil for _, t in ipairs(c.tasks or {}) do hasGuides = hasGuides or t.guide ~= nil end end
assert(hasGuides and P.offer.problem == "guides") talk() be(ann) assert(P.members[1].answer.state == "guides")
-- asked by a window: the reason in place of a yes, never in combat, nothing by a click too early
do
    be(bob) local OP = GF.OfferPopup OP.Check() assert(OP.frame:IsShown() and not OP.frame.accept:IsShown() and OP.frame.text.text:find(GF.L.PARTY_NEEDS_GUIDES, 1, true))
    bob.hidden = {} be(ann) P.Share(copy) talk() be(bob) assert(P.offer and not P.offer.problem and OP.frame.accept:IsShown())
    MOCK_COMBAT = true OP.Close() OP.Check() assert(not OP.frame:IsShown()) MOCK_COMBAT = false OP.Check() assert(OP.frame:IsShown())
    OP.Accept() assert(not OP.isBuilding, "a click too early counts")
    local real = GetTime GetTime = function() return real() + 5 end OP.Accept() RunTimers() GetTime = real
    assert(not OP.isBuilding and not OP.frame:IsShown() and not P.offer, "not built") talk() be(ann) assert(P.members[1].answer.state == "yes")
end
bob.hidden = {} P.Share(copy) talk() be(bob) P.Decline() talk() be(ann) assert(P.members[1].answer.state == "no")
-- tabs: guides side by side, each keeps its step
do
    be(bob) local T, SW, GT = GF.Tabs, GF.StepWindow, GF.GuideTabs T.Sync() local list, active = T.List() assert(#list == 1 and active == 1)
    local first, second = source.GetActive(), nil
    for _, ref in ipairs(source.GetGuides()) do if ref.id ~= first.id and A.Print(ref) and ref.name:find("^%d") then second = ref break end end
    SW.Create() SW.Read() assert(GT.frame:IsShown() and GT.buttons[1]:IsShown() and GT.add:IsShown())
    assert(T.Open(second)) RXPNS.SaveGuideProgress(RXPNS.currentGuide, 7) SW.Read()
    list, active = T.List() assert(#list == 2 and active == 2 and source.GetActive().id == second.id and GT.buttons[2]:IsShown() and GT.buttons[2].line:IsShown() and not GT.buttons[1].line:IsShown())
    -- on the other side where the screen ends
    do local get = SW.frame.GetLeft SW.frame.GetLeft = function() return 5 end SW.Read() assert(GT.side == "RIGHT") SW.frame.GetLeft = function() return 500 end SW.Read() assert(GT.side == "LEFT") SW.frame.GetLeft = get end
    GT.buttons[1].scripts.OnClick(GT.buttons[1], "LeftButton") assert(source.GetActive().id == first.id and select(2, T.List()) == 1)
    assert(T.Open(second)) assert(#T.List() == 2 and select(2, source.GetActive()) == 7, "opened twice or lost its step")
    -- the guide addon goes on by itself: the tab goes with it
    local third for _, ref in ipairs(source.GetGuides()) do if ref.id ~= first.id and ref.id ~= second.id and A.Print(ref) then third = ref break end end
    source.Activate(third) T.Sync() list, active = T.List() assert(#list == 2 and active == 2 and list[2].id == third.id)
    MOCK_COMBAT = true local ok, err = T.Select(1) assert(not ok and err == GF.L.IN_COMBAT and select(2, T.List()) == 2) MOCK_COMBAT = false
    assert(#GT.Rows() == 5) GF.Settings.Set("trackerView", "ultra") SW.Read()
    -- the smallest view has them on top, side by side
    do
        local one, two, more = GT.buttons[1], GT.buttons[2], GT.add
        assert(GT.frame:IsShown() and GT.side == "TOP" and GT.Above() > 0 and GT.frame.points[1][1] == "BOTTOMLEFT")
        assert(one.points[1][5] == two.points[1][5] and two.points[1][4] == one:GetWidth() and more.points[1][4] == 2 * one:GetWidth())
        assert(GT.shell:GetWidth() == 3 * one:GetWidth() and GT.shell:GetWidth() < SW.frame:GetWidth())
        local get = SW.frame.GetTop SW.frame.GetTop = function() return UIParent:GetHeight() end SW.Read() assert(GT.side == "BOTTOM" and GT.Above() == 0) SW.frame.GetTop = get SW.Read() assert(GT.side == "TOP")
    end
    -- tabs and menu have room beside each other, even five in the narrowest window
    do
        local real, wide = T.List, GF.Settings.Get("trackerWidth") local open, now = real()
        T.List = function() return { open[1], open[2], open[1], open[2], open[1] }, now end GF.Settings.Set("trackerWidth", 220) SW.signature = nil SW.Read()
        assert(GT.shell:GetWidth() + GT.menu.shell:GetWidth() + 2 * 16 < SW.frame:GetWidth() and GT.flatWidth >= 20)
        T.List = real GF.Settings.Set("trackerWidth", wide) SW.signature = nil SW.Read()
    end
    GF.Settings.Set("trackerView", "compact") assert(not GT.menu:IsShown() and GT.side == "LEFT" and GT.Above() == 0 and GT.buttons[2].points[1][4] == 0)
    assert(T.Close(2)) assert(#T.List() == 1 and source.GetActive().id == first.id and not T.Close(1))
    GF.Settings.Set("trackerView", "ultra") SW.Read() assert(not GT.frame:IsShown(), "a single tab needs no room") GF.Settings.Set("trackerView", "compact") assert(GT.frame:IsShown())
    local rows = GF.GuideMenu.Rows(true) assert(rows[1].text == GF.L.TAB_NEW_TITLE)
    -- a guide that is gone closes its tab
    assert(T.Open(second)) assert(T.Select(1)) bob.hidden[second.name] = true assert(not T.Select(2) and #T.List() == 1) bob.hidden = {}
end
-- one shows the step, everybody checks whether they can do it
do
    local function find(test) for _, id in ipairs(GF.QuestData.AllIds()) do if GF.QuestData.IsForPlayer(id) and test(id) then return id end end end
    local QD = GF.QuestData
    be(bob) bob.done, bob.log = {}, {} DONE, LOG = bob.done, bob.log
    local simple = find(function(id) return #QD.Prerequisites(id) == 0 and QD.RequiredLevel(id) <= 15 end)
    local chained = find(function(id) local g = QD.Prerequisites(id) return #g == 1 and #g[1] == 1 and QD.RequiredLevel(id) <= 15 and #QD.Prerequisites(g[1][1]) == 0 and QD.RequiredLevel(g[1][1]) <= 15 and QD.IsForPlayer(g[1][1]) end)
    local high = find(function(id) return #QD.Prerequisites(id) == 0 and QD.RequiredLevel(id) > 30 end)
    local mage for _, id in ipairs(QD.AllIds()) do if not mage and not QD.IsForPlayer(id) then mage = id end end
    local before = QD.Prerequisites(chained)[1][1]
    local Y = GF.Sync
    local function check(...) return table.concat(Y.Check({ ... }), " ") end
    local function task(kind, id) return { kind = kind, id = id } end
    assert(check(task("a", simple)) == "" and check(task("c", simple)) == "q" .. simple and check(task("a", simple), task("t", simple)) == "")
    assert(check(task("a", chained)) == "p" .. chained .. "." .. before and check(task("a", high)) == "l" .. high .. "." .. QD.RequiredLevel(high) and check(task("t", mage)) == "x" .. mage)
    LOG[simple] = true assert(check(task("t", simple)) == "r" .. simple and check(task("c", simple)) == "") LOG[simple] = nil
    DONE[simple] = true assert(check(task("t", simple)) == "") DONE[simple] = nil
    DONE[before] = true assert(check(task("a", chained)) == "") DONE[before] = nil
    assert(Y.Describe("q" .. simple):find(QD.Name(simple), 1, true) and Y.Describe("p" .. chained .. "." .. before):find(QD.Name(before), 1, true) and Y.TargetOf("q" .. simple))
    -- Ann shows hers: Bob hears what is missing, and so does Ann
    -- RestedXP's own window is not part of the test, so the step is only noted.
    local realStep = RXPNS.SetStep RXPNS.SetStep = function(n) RXPNS.SaveGuideProgress(RXPNS.currentGuide, n) end
    assert(source.Activate(common)) RXPNS.SaveGuideProgress(RXPNS.currentGuide, 3) GF.Tabs.Sync()
    be(ann) assert(source.Activate(common)) RXPNS.SaveGuideProgress(RXPNS.currentGuide, 12)
    local step, real = RXPNS.currentGuide.steps[12], A.CurrentTasks
    A.CurrentTasks = function() return { task("c", simple), task("a", chained) } end
    assert(GF.Sync.Start()) talk() local mine = GF.Sync
    be(bob) assert(Y == GF.Sync and Y.leader == "Ann Thorn" and #Y.problems == 2 and Y.place.step == 12)
    local W1 = GF.GroupWindow W1.Create() W1.Read() assert(W1.frame:IsShown())
    local function says(text) for _, line in ipairs(W1.Lines()) do if line.text:find(text, 1, true) then return line end end end
    assert(says(GF.L.SYNC_TITLE:format("Ann")) and says(Y.Describe(Y.problems[1])).onClick and says(GF.L.SYNC_GO))
    says(Y.Describe(Y.problems[1])).onClick() assert(GF.Trip.target) GF.Trip.SetTarget(nil)
    says(GF.L.SYNC_GO).onClick() assert(select(2, source.GetActive()) > 3 and A.FindPlace(Y.place).ahead == 0, "did not get to the step")
    be(ann) assert(#P.members[1].problems == 2) GF.GroupWindow.Create() GF.GroupWindow.Read()
    be(bob) LOG[simple], DONE[before] = true, true Y.Tell() talk() be(ann) assert(#P.members[1].problems == 0)
    -- the guide of the other one is not quite the same: both hear about it
    do
        be(ann) local own = assert(A.Outline()) assert(own == A.Outline() and own.steps > 20 and #own.quests > 5)
        be(bob) assert(P.members[1].outline and P.members[1].outline.steps == own.steps)
        local mineToo = assert(A.Outline()) local more, less, realOutline = nil, mineToo.quests[1], A.Outline
        for _, id in ipairs(QD.AllIds()) do if id == mage then more = id end end
        P.members[1].outline.quests[less], P.members[1].outline.quests[more] = nil, true
        local d = assert(Y.Difference(P.members[1])) assert(tContains(d.theirs, more) and tContains(d.mine, less) and not d.isLength)
        assert(Y.ReasonOf(more) == GF.L.DIFF_CLASS)
        local line for _, l in ipairs(W1.Lines()) do if l.about then line = l end end
        assert(line and line.icon == "alert" and table.concat(line.about, "|"):find(QD.Name(more), 1, true)) W1.Read()
        for _, row in pairs(W1.rows) do if row.about then row.scripts.OnEnter(row) row.scripts.OnLeave(row) end end
        P.members[1].outline.guide = "00" assert(not Y.Difference(P.members[1])) P.members[1].outline = nil assert(not Y.Difference(P.members[1]))
        W.Receive("Ann Thorn", "D1:1:1:nonsense") W.Receive("Ann Thorn", "D1:1:1:" .. W.Pack("%;x;1")) assert(not P.members[1].outline)
        W.Receive("Ann Thorn", "D1:1:1:" .. W.Pack(own.guide .. ";" .. (own.steps + 1) .. ";" .. P.WriteIds(mineToo.quests)))
        assert(Y.Difference(P.members[1]).isLength)
        W.Receive("Ann Thorn", "D1:1:1:" .. W.Pack(own.guide .. ";" .. mineToo.steps .. ";" .. P.WriteIds(mineToo.quests)))
        assert(not Y.Difference(P.members[1]))
        assert(realOutline == A.Outline)
    end
    -- another guide is running: opened in a tab beside it
    be(bob) local elsewhere for _, ref in ipairs(source.GetGuides()) do if ref.id ~= common.id and A.Print(ref) then elsewhere = ref break end end
    assert(source.Activate(elsewhere)) GF.Tabs.Sync() assert(says(GF.L.SYNC_OPEN)) says(GF.L.SYNC_OPEN).onClick()
    assert(source.GetActive().id == common.id and #GF.Tabs.List() == 2 and A.FindPlace(Y.place).ahead == 0)
    -- the next step reaches everybody, the end as well
    be(ann) RXPNS.SaveGuideProgress(RXPNS.currentGuide, 14) mine.Tell() talk() be(bob) assert(Y.place.step == 14)
    -- whoever is done waits for the others, maps and arrow lead back to them
    do
        local Wa, SW, T = GF.Wait, GF.StepWindow, GF.Trip
        local function at(who, step) be(who) RXPNS.SaveGuideProgress(RXPNS.currentGuide, step) GF.Wait.Look() end
        LOG[simple] = true
        A.CurrentTasks = function() return { task("c", simple) } end
        at(ann, 14) P.Tell() talk() at(bob, 14) P.Tell() talk()
        assert(Y.leader and not Wa.Text() and Wa.Step() == nil, "waits at the same step")
        at(bob, 15) assert(Wa.Text() == GF.L.WAIT_FOR:format("Ann") and Wa.Step() == 14, tostring(Wa.Text()))
        P.members[1].have, P.members[1].need = 3, 10 assert(Wa.Text():find("(3/10)", 1, true))
        SW.Read() assert(SW.wait:IsShown() and SW.wait.text.text == Wa.Text())
        GF.Settings.Set("trackerView", "ultra") SW.Read() assert(SW.wait:IsShown()) GF.Settings.Set("trackerView", "compact")
        -- far ahead meanwhile: still the step of the slowest
        at(bob, 16) at(bob, 17) assert(Wa.Step() == 14)
        be(ann) assert(not GF.Wait.Text(), "the slowest waits")
        at(ann, 16) P.Tell() talk() be(bob) Wa.Look() assert(Wa.Step() == 16, "goes not along")
        at(ann, 17) P.Tell() talk() be(bob) Wa.Look() assert(not Wa.Text() and Wa.Step() == nil, "waits for ever") SW.Read() assert(not SW.wait:IsShown())
        -- on without the others, but only this time
        at(bob, 18) assert(Wa.Text()) SW.Read() SW.wait.scripts.OnClick(SW.wait) assert(not Wa.Text() and not SW.wait:IsShown())
        Wa.Look() assert(not Wa.Text()) at(bob, 19) assert(Wa.Text())
        -- nobody waits for those who are gone, who can never do it, or against the player's will
        local real = UnitIsConnected UnitIsConnected = function() return false end Wa.Look() assert(not Wa.Text()) UnitIsConnected = real Wa.Look() assert(Wa.Text())
        P.members[1].problems = { "x1" } Wa.Look() assert(not Wa.Text()) P.members[1].problems = nil
        GF.Settings.Set("partyWait", false) Wa.Look() assert(not Wa.Text()) GF.Settings.Set("partyWait", true)
        -- back again, or a step without anything to do: no reason to wait
        at(bob, 19) at(bob, 18) assert(not Wa.Text()) at(bob, 16) assert(not Wa.Text())
        at(bob, 17) A.CurrentTasks = function() return {} end at(bob, 18) at(bob, 19) assert(not Wa.Text() or Wa.Step() == 17)
        at(bob, 14) at(ann, 14) P.Tell() talk() be(bob)
        W.Receive("Ann Thorn", "O1:1:1:3;x") W.Receive("Ann Thorn", "O1:1:1:999999;1") W.Receive("Ann Thorn", "O1:1:1:4;9") assert(P.members[1].have == 4 and P.members[1].need == 9)
        LOG[simple] = nil
    end
    -- a quest one has and the other lacks
    do
        be(bob) local old, selected, pushed = C_QuestLog, 7, nil
        C_QuestLog = { IsPushableQuest = function(id) return id == simple end, SetSelectedQuest = function(id) selected = id end, GetSelectedQuest = function() return selected end }
        QuestLogPushQuest = function() pushed = selected end GetQuestLogPushable = function() return selected == before end
        assert(not Y.Shareable("q" .. simple), "shares what Bob does not have")
        LOG[simple], LOG[before], LOG[high] = true, true, true
        assert(Y.Shareable("q" .. simple) == simple and Y.Shareable("p" .. chained .. "." .. before) == before and not Y.Shareable("q" .. high) and not Y.Shareable("l" .. simple .. ".20") and selected == 7)
        P.members[1].problems = { "q" .. simple } local leader = Y.leader Y.leader = "Somebody"
        local line for _, l in ipairs(W1.Lines()) do if l.side == GF.L.SYNC_SHARE then line = l end end
        assert(line).onClick() assert(pushed == simple) pushed = nil line.onClick() assert(not pushed, "asks twice")
        Y.leader, P.members[1].problems = leader, nil
        C_QuestLog, QuestLogPushQuest, GetQuestLogPushable = old, nil, nil LOG[simple], LOG[before], LOG[high] = nil, nil, nil
    end
    -- no words of the guide on the way
    assert(not text:find(common.name, 1, true))
    RXPNS.SetStep = realStep be(ann) A.CurrentTasks = real mine.Stop() talk() be(bob) assert(not Y.leader and not says(GF.L.SYNC_GO))
    W.Receive("Ann Thorn", "G1:1:1:%%%") W.Receive("Ann Thorn", "G1:1:1:;;;;") W.Receive("Ann Thorn", "N1:1:1:" .. ("q1,"):rep(60)) assert(#P.members[1].problems <= 5)
end
be(ann)
-- a stranger, or somebody who keeps to themselves
W.Receive("Eve Moor", "H1:1:1:1;60;1;0") assert(#P.members == 1) W.Receive("Bob Vale", "Z1:1:1:") W.Receive("Bob Vale", "R1:9999:3:x") W.Receive("Bob Vale", "S1:1:1:%%%")
GF.Settings.Set("partyShare", false) P.Tell() talk() be(bob) assert(P.members[1].place == nil) GF.Settings.Set("partyShare", true)
-- the weakest decides what is still worth it
be(ann) assert(R.LowestLevel() == 15) inGroup = false P.OnEvent("GROUP_ROSTER_UPDATE") assert(R.LowestLevel() == nil and #P.members == 0) inGroup = true
assert(longest <= 255)
print("  group: ok")
