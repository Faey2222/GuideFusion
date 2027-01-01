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
local XP, RESTED = 0, nil
function UnitXP() return XP end
function GetXPExhaustion() return RESTED end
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
do -- experience: seen by the other one, told now and then only, gone where it says nothing
    local needed = UnitXPMax()
    assert(P.members[1].experience == nil)
    be(bob) XP, RESTED = UnitXPMax() * 0.634, UnitXPMax() * 0.4505 now = now + 6 GF.Session.Begin(true) P.Tell() talk()
    be(ann) XP, RESTED = 0, nil
    local seen = P.members[1].experience assert(math.abs(seen.share - 0.634) < 0.0011 and math.abs(seen.rested - 0.45) < 0.0011)
    local G = GF.GroupWindow G.Create() G.Read()
    local function bar() for i, line in ipairs(G.Lines()) do if line.experience then return line, G.rows[i], G.rows[i].badge end end end
    local line, row, shown = bar()
    -- what the tip says: names and values, a gap as "|"
    local function tells(of)
        local Tip, said, pair, gap = GF.Tip, {}, GF.Tip.AddPair, GF.Tip.AddGap
        Tip.AddPair, Tip.AddGap = function(_, name, value) said[#said + 1] = name .. "=" .. value end, function() said[#said + 1] = "|" end
        of.tellFigures() Tip.AddPair, Tip.AddGap = pair, gap
        return table.concat(said, " ")
    end
    local function big(number) return (("%d"):format(number):gsub("^(%d+)(%d%d%d)$", "%1,%2")) end
    do
        local text, bobs = tells(line), P.members[1] local f = assert(bobs.figures, "no figures")
        assert(f.needed == GF.Composer.Needed(15) and f.gained == 0)
        assert(text:find("Experience=" .. big(f.xp) .. " / " .. big(f.needed) .. " (63.", 1, true) and text:find("Rested=+" .. big(f.rested), 1, true) and text:find("XP per hour=- Time to level 16=-", 1, true), text)
        W.Receive("Bob Vale", "E1:1:1:6000;12000;0;1500;1800") now = now + 1800 text = tells(line)
        assert(text:find("Experience=6,000 / 12,000 (50.0%) Rested=- | Session began=", 1, true) and text:find("Length of the session=1 h 0 min XP this session=1,500 XP per hour=1,500 Time to level 16=4 h 0 min", 1, true), text)
        G.Read() row.scripts.OnEnter(row) row.scripts.OnLeave(row)
        for _, bad in ipairs({ "-", "", "1;2;3;4", "1;0;0;0;0", "1;2;3;4;x", "1;2;3;4;1234567890" }) do W.Receive("Bob Vale", "E1:1:1:" .. bad) assert(bobs.figures == nil, bad) end
        text = tells(line) assert(text == "Experience=63.4% Rested=+45.0%" or text:find("^Experience=63%.%d%% Rested=%+4%d%.%d%%$"), text)
    end
    do -- the own session: a new level counts on, a reload does not end it, a login does
        local Se, kept, clock, xp = GF.Session, GuideFusionRoutes.session, time, XP
        local at = 5000 time = function() return at end
        XP = 100 Se.Begin(true) at = 5060 XP = 300 Se.Count() Se.Count() assert(Se.Figures().gained == 200 and Se.Figures().seconds == 60)
        local top = UnitXPMax() XP = 50 PLAYER.level = PLAYER.level + 1 Se.Count() Se.Count() assert(Se.Figures().gained == top - 100 + 50, Se.Figures().gained)
        Se.Begin(false) assert(Se.Figures().gained == top - 50) at = 9000 Se.Begin(true) assert(Se.Figures().gained == 0 and Se.Figures().seconds == 0)
        PLAYER.level, XP, time, GuideFusionRoutes.session = PLAYER.level - 1, xp, clock, kept
    end
    assert(shown:IsShown() and row.tellFigures and row.badge.count.text == "15")
    assert(math.abs(shown.reached.share - 0.634) < 0.0011 and shown.rested.share == 1 and shown.reached.left:IsShown())
    row.scripts.OnEnter(row) row.scripts.OnLeave(row)
    -- a new value is drawn although no text changed, and more rest than room stays inside
    W.Receive("Bob Vale", "X1:1:1:900;1500") G.Read() line, row = bar()
    assert(math.abs(shown.reached.share - 0.9) < 0.0011 and shown.rested.share == 1)
    W.Receive("Bob Vale", "X1:1:1:200;100") G.Read() assert(not shown.reached.left:IsShown() and shown.reached.right.rotation > -math.pi and math.abs(shown.rested.share - 0.3) < 0.0011)
    W.Receive("Bob Vale", "X1:1:1:999;0") line = bar() assert(tells(line) == "Experience=99.9% Rested=-", tells(line))
    do -- finished quests: told in a message of their own, drawn before the rest
        W.Receive("Bob Vale", "X1:1:1:200;100") W.Receive("Bob Vale", "W1:1:1:250;3000") G.Read() line = bar()
        assert(math.abs(shown.worth.share - 0.45) < 0.0011 and math.abs(shown.rested.share - 0.55) < 0.0011 and math.abs(shown.reached.share - 0.2) < 0.0011)
        assert(tells(line):find("Quests to turn in=+3,000 (25.0%) Rested=", 1, true), tells(line))
        W.Receive("Bob Vale", "X1:1:1:800;100") G.Read() line = bar() assert(shown.worth.share == 1 and tells(line):find("enough for level 16", 1, true), tells(line))
        W.Receive("Bob Vale", "W1:1:1:x") G.Read() assert(shown.worth.share == 0 and not P.members[1].experience.worth)
        W.Receive("Bob Vale", "W1:1:1:250;3000") W.Receive("Bob Vale", "W1:1:1:0;0") assert(not P.members[1].experience.worth)
        local log, reward = C_QuestLog, GetQuestLogRewardXP
        local quests = { { isHeader = true }, { questID = 1 }, { questID = 2 }, { questID = 3 } }
        C_QuestLog = setmetatable({ GetNumQuestLogEntries = function() return #quests end, GetInfo = function(i) return quests[i] end, IsComplete = function(id) return id ~= 2 end }, { __index = log })
        GetQuestLogRewardXP = function(id) return id * 100 end assert(GF.Session.Worth() == 400, GF.Session.Worth())
        local function worth() RunTimers() local text for _, m in ipairs(wire) do text = m.text:match("^W%d+:1:1:(.*)$") or text end wire = {} return text end
        wire = {} now = now + 7 P.Tell() assert(worth() == ("%d;400"):format(math.floor(400 / needed * 1000))) now = now + 7 P.Tell() assert(not worth())
        quests = {} now = now + 7 P.Tell() assert(worth() == "0;0", "stays after the quest was turned in")
        C_QuestLog, GetQuestLogRewardXP = log, reward assert(GF.Session.Worth() == 0) now = now + 7
    end
    P.members[1].level = 60 assert(not bar()) G.Read() assert(shown.reached.share == 1 and shown.rested.share == 0) P.members[1].level = 15 assert(bar())
    for _, bad in ipairs({ "-", "", "x;y", "12345;1", "5" }) do W.Receive("Bob Vale", "X1:1:1:" .. bad) assert(not bar(), bad) W.Receive("Bob Vale", "X1:1:1:5;5") end
    -- not more often than every few seconds, and nothing at the highest level or if it is not shared
    local function sent() RunTimers() local text for _, m in ipairs(wire) do text = m.text:match("^X%d+:1:1:(.*)$") or text end wire = {} return text end
    now = now + 6 XP = needed * 0.2 P.Tell() assert(sent() == "200;0") local at = now
    XP = needed * 0.3 now = at + 1 P.Tell() assert(not sent()) now = at + 7 P.Tell() assert(sent() == "300;0") now = now + 7 P.Tell() assert(not sent())
    GF.Settings.Set("partyShare", false) now = now + 7 P.Tell() assert(sent() == "-") GF.Settings.Set("partyShare", true)
    now = now + 7 P.Tell() assert(sent() == "300;0") ann.level = 60 now = now + 7 P.Tell() assert(sent() == "-") ann.level = 17
    -- without GuideFusion the messages of Readycheck do, only from the group and never against what GuideFusion says
    do
        local bobs, RC, frame = P.members[1], GF.Readycheck, nil
        -- only the frames of the second GuideFusion are in the list
        local heard, theirs = {}, GF2.Readycheck local real = theirs.Receive
        for _, f in ipairs(ALL_FRAMES) do if f.scripts.OnEvent then for i = 1, 8 do local _, up = debug.getupvalue(f.scripts.OnEvent, i) if up == theirs then frame = f end end end end
        theirs.Receive = function(sender, message) heard[#heard + 1] = sender .. message end
        for _, m in ipairs({ { "FQP", "a", "PARTY" }, { "FQP", "b", "GUILD" }, { "Other", "c", "PARTY" }, { "FQP", "d", "INSTANCE_CHAT" }, { "FQP", nil, "PARTY" } }) do
            assert(frame, "no listener").scripts.OnEvent(frame, "CHAT_MSG_ADDON", m[1], m[2], m[3], "Bob") end
        assert(table.concat(heard, ",") == "Boba,Bobd", table.concat(heard, ",")) theirs.Receive = real
        local function hears(message, sender) RC.Receive(sender or "Bob-Vale", message) end
        W.Receive("Bob Vale", "X1:1:1:-") hears("X|15|500|1000|250|0|3|16|-1") assert(bobs.tellsExperience and not bar(), "against the wish")
        bobs.tellsExperience, bobs.hasAddon = nil, false
        for _, bad in ipairs({ "X", "X|15", "X|15|a|b|c", "X|15|5|0|0", "Q|15|5|10|0", "" }) do hears(bad) assert(not bar(), bad) end
        hears("X|15|500|1000|250|0", "Eve Moor") assert(not bar())
        hears("X|15|500|1000|250|0|3|16|-1") local l = bar() assert(tells(l) == "Experience=500 / 1,000 (50.0%) Rested=+250", tells(l))
        local revision = P.revision hears("X|15|500|1000|250|0|2|16|-1") assert(P.revision == revision, "drawn for bags")
        hears("X|15|2000|1000||0") assert(bobs.experience.share == 1 and bobs.experience.rested == 0)
        W.Receive("Bob Vale", "X1:1:1:100;0") hears("X|15|500|1000|250") assert(bobs.experience.share == 0.1) bobs.hasAddon = true
    end
    XP, RESTED = 0, nil G.frame:Hide() now = now + 7 P.Tell() talk()
end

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
    do -- the letters on the tabs
        local TL = GF.TabLabels
        for name, short in pairs({ ["Westliche Pestl\195\164nder"] = "WPL", ["\195\150stliche Pestl\195\164nder"] = "\195\150PL", ["Eastern Plaguelands"] = "EPL",
            ["Un'Goro-Krater"] = "UNG", ["Un'Goro Krater"] = "UNG", Tanaris = "TAN", ["The Barrens"] = "BAR", ["Loch Modan"] = "LOM", ["Dun Morogh"] = "DMO", ["Stranglethorn Vale"] = "STV",
            ["Stonetalon/Barrens/Ashenvale"] = "STO", ["Dynamischer Guide"] = "DYN", ["Gruppen-Guide"] = "GRU", ["Loch Modan, Redridge Mountains & Westfall"] = "LOM",
            ["Zephras Isle V2"] = "ZEI", ["Erkundung: Kalimdor"] = "KAL", ["B\195\182se Schlucht"] = "B\195\150S", ["S\195\188mpfe des Elends"] = "S\195\156E", ["Tirisfal (Orc/Troll)"] = "TIR", X = "X", ["12"] = "", Guide = "GUI" }) do
            assert(TL.Short(name) == short, name .. " is " .. TL.Short(name)) end
        local all = TL.Of({ "Schlingendorntal", "Schattenhochland", "Dynamischer Guide 20-30", "Dynamischer Guide 30-40", "Dynamischer Guide 20-30" })
        assert(all[1] == "SCH" and all[3] == "DYN", all[3]) local seen = {} for _, short in ipairs(all) do assert(not seen[short], short .. " twice") seen[short] = true end
    end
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
        assert(line and line.icon == "branch" and not line.side and not line.onClick and table.concat(line.about, "|"):find(QD.Name(more), 1, true)) W1.Read()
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
-- guides that lead to different places: whoever has the longer way can go along with the other one
do
    do -- a reload does not end leading, but a login, a stop and somebody else who leads do
        local Sy, before = GF.Sync, me
        if Sy.leader or Sy.isLeader then Sy.Stop() end assert(Sy.Start() and GuideFusionRoutes.leads)
        local function reload(isReload) Sy.Stop() GuideFusionRoutes.leads = true Sy.Begin(isReload) end -- what is saved outlives the state
        local function later(seconds) now = now + seconds Sy.Resume() end
        reload(true) later(1) assert(not Sy.isLeader, "does not wait for others") later(5) assert(not Sy.isLeader) later(4) assert(Sy.isLeader and GuideFusionRoutes.leads, "has to be started again")
        reload(false) later(1) later(20) assert(not Sy.isLeader and not GuideFusionRoutes.leads, "goes on after a login")
        Sy.Start() Sy.Stop() Sy.Begin(true) later(1) later(20) assert(not Sy.isLeader, "goes on although it was ended")
        reload(true) later(1) local place = A.Place() W.Receive(other.name .. " " .. other.surname, ("G1:1:1:%s;%d;%d;%s;%d;%d;"):format(place.guide, place.chapter, place.line, place.mark, place.step, place.total))
        assert(Sy.leader) later(20) assert(not Sy.isLeader and Sy.leader and not GuideFusionRoutes.leads, "takes over from somebody else") Sy.Stop()
        local members = P.members P.members = {} reload(true) later(1) later(60) assert(not Sy.isLeader) later(40) assert(not GuideFusionRoutes.leads, "leads a later group") P.members = members wire = {}
        assert(me == before)
    end
    be(bob) wire = {} if GF.Sync.leader or GF.Sync.isLeader then GF.Sync.Stop() end be(ann) if GF.Sync.leader or GF.Sync.isLeader then GF.Sync.Stop() end talk()
    local spots = { Ann = { wx = 0, wy = 0, instance = 1 }, Bob = { wx = 10, wy = 0, instance = 1 } }
    local goals = { Ann = { wx = 50, wy = 0, instance = 1, mode = "walk", kind = "complete" }, Bob = { wx = 900, wy = 0, instance = 1, mode = "walk", kind = "accept" } }
    local quest = GF.QuestData.AllIds()[1] local saved = {}
    for _, who in ipairs({ ann, bob }) do be(who)
        saved[who] = { GF.Trip.PlayerPoint, GF.Trip.OwnGoal, GF.World.Library, A.CurrentTasks, A.FindPlace, A.Place }
        GF.Trip.PlayerPoint = function() return spots[who.name] end GF.Trip.OwnGoal = function() return goals[who.name] end
        A.CurrentTasks = function() return { { kind = "c", id = quest } } end
        A.Place = function() return { guide = who.guideSign, chapter = 1, line = 1, mark = "", step = 3, total = 9 } end
        A.FindPlace = function(place) return place.guide == who.guideSign and { ahead = 0, isSame = true, text = "x" } or nil end
        local library = GF.World.Library() local unit = setmetatable({ GetUnitWorldPosition = function() local s = spots[who == ann and "Bob" or "Ann"] if s then return s.wx, s.wy, s.instance end end }, { __index = library })
        GF.World.Library = function() return unit end
        GF.Settings.Set("trackerView", "compact") P.members[1].company, P.members[1].goal = nil, nil
    end
    ann.guideSign, bob.guideSign = "aa", "bb"
    --- Everybody looks around for some seconds.
    local function pass(seconds) for _ = 1, seconds do now = now + 1 for _, who in ipairs({ ann, bob }) do be(who) P.Tell() GF.Companion.Look() end now = now + 3 talk() end end
    be(bob) local C, T, SW, G = GF.Companion, GF.Trip, GF.StepWindow, GF.GroupWindow G.Create()
    if not SW.frame then SW.Create() end
    pass(3) be(bob) assert(P.members[1].goal and P.members[1].goal.wx == 50 and P.members[1].goal.tasks[1].id == quest) assert(not C.offer, "too early")
    pass(6) be(bob) assert(C.offer == P.members[1] and not C.name, "not offered") be(ann) assert(not GF.Companion.offer, "her own way is shorter") be(bob)
    local L = GF.L SW.Read() assert(SW.wait:IsShown() and SW.wait.text.text == L.COMPANY_OFFER:format("Ann") and SW.wait.skip.text == L.COMPANY_GO)
    SW.wait.scripts.OnEnter(SW.wait) SW.wait.scripts.OnLeave(SW.wait)
    -- a right click: not now, until both were on the same way again
    SW.wait.scripts.OnClick(SW.wait, "RightButton") assert(not C.offer and not C.name) pass(8) be(bob) assert(not C.offer, "asks again")
    ann.guideSign = "bb" pass(2) ann.guideSign = "aa" pass(9) be(bob) assert(C.offer)
    -- accepted: arrow and step window follow her, his own guide keeps its place
    SW.Read() local texts = function() local t = {} for _, row in ipairs(SW.rows) do if row:IsShown() then t[#t + 1] = row.text.text end end return table.concat(t, "|") end
    SW.wait.scripts.OnClick(SW.wait, "LeftButton") assert(C.name == "Ann Thorn" and T.Goal().wx == 50 and T.Goal().kind == "complete" and T.Purpose() == T.Goal())
    SW.Read() assert(texts():find(L.COMPANY_WITH:format("Ann Thorn"), 1, true) and texts():find(GF.Sync.TaskText({ kind = "c", id = quest }), 1, true), texts())
    assert(SW.wait.skip.text == L.COMPANY_END and SW.frame.count.text ~= "")
    GF.Settings.Set("trackerView", "ultra") SW.Read() assert(texts():find("Ann Thorn", 1, true) and not SW.rows[1].onClick, "a click would finish the own step") GF.Settings.Set("trackerView", "compact")
    -- her next goal, and she hears that he is with her
    goals.Ann = { wx = 70, wy = 5, instance = 1, mode = "walk", kind = "complete" } pass(2) be(bob) assert(T.Goal().wx == 70)
    be(ann) assert(P.members[1].company == "Ann Thorn" and not GF.Companion.CanStart(P.members[1]) and not GF.Companion.Start(P.members[1]))
    GF.GroupWindow.Create() local with for _, line in ipairs(GF.GroupWindow.Lines()) do with = with or line.note == L.COMPANY_WITH_YOU end assert(with)
    -- nothing known about her goal: to herself, and a few steps do not matter
    goals.Ann = nil pass(2) be(bob) assert(T.Goal().wx == 0 and T.Goal().kind == "target") local node = T.Goal()
    spots.Ann = { wx = 20, wy = 0, instance = 1 } pass(1) be(bob) assert(T.Goal() == node) spots.Ann = { wx = 60, wy = 0, instance = 1 } pass(1) be(bob) assert(T.Goal().wx == 60)
    spots.Ann = nil pass(1) be(bob) assert(T.Goal() and not T.Goal().wx) T.Look() SW.Read() if not GF.Arrow.frame then GF.Arrow.Create() end GF.Arrow.Update(true) assert(texts():find(L.COMPANY_POSITION, 1, true))
    spots.Ann, goals.Ann = { wx = 0, wy = 0, instance = 1 }, { wx = 50, wy = 0, instance = 1, mode = "walk", kind = "complete" }
    -- on the same way again: his own guide takes over
    pass(3) be(bob) assert(C.name) ann.guideSign = "bb" pass(8) be(bob) assert(not C.name and T.Goal().wx == 900, "does not go back") SW.Read() assert(not texts():find("Ann Thorn", 1, true) and not SW.wait:IsShown())
    -- without asking, and back once the own way is shorter
    ann.guideSign = "aa" GF.Settings.Set("partyCompanyAuto", true) pass(9) be(bob) assert(C.name == "Ann Thorn", "not by itself")
    goals.Bob = { wx = 12, wy = 0, instance = 1, mode = "walk", kind = "accept" } spots.Bob = { wx = 400, wy = 0, instance = 1 } goals.Ann.wx = 900 pass(1)
    goals.Ann = { wx = 900, wy = 0, instance = 1, mode = "walk", kind = "complete" } goals.Bob = { wx = 420, wy = 0, instance = 1, mode = "walk", kind = "accept" } pass(9) be(bob) assert(not C.name, "stays although it is farther")
    GF.Settings.Set("partyCompanyAuto", false)
    -- a click on her card does the same; both at once: one of them leads
    G.Read() local head for i, line in ipairs(G.Lines()) do if line.member then head = head or i end end
    G.rows[head].scripts.OnEnter(G.rows[head]) G.rows[head].scripts.OnClick(G.rows[head]) assert(C.name == "Ann Thorn")
    be(ann) P.members[1].company = nil assert(GF.Companion.Start(P.members[1])) pass(3)
    local count = 0 for _, who in ipairs({ ann, bob }) do be(who) count = count + (GF.Companion.name and 1 or 0) end assert(count == 1, "both follow each other: " .. count)
    -- nonsense, not shared, and gone
    be(bob) C.Stop() be(ann) GF.Companion.Stop() pass(2) be(bob)
    for _, bad in ipairs({ "", "x", "1;2", "1;9999999;0;", "e;", "1;2;3;zz" }) do W.Receive("Ann Thorn", "T1:1:1:" .. bad) assert(not P.members[1].goal and not P.members[1].company, bad) end
    be(ann) GF.Settings.Set("partyShare", false) pass(2) be(bob) assert(not P.members[1].goal) be(ann) GF.Settings.Set("partyShare", true) pass(2) be(bob) assert(P.members[1].goal)
    assert(C.Start(P.members[1])) local members = P.members P.members = {} C.Look() assert(not C.name and T.Goal() == goals.Bob) P.members = members
    assert(C.Start(P.members[1])) local online = UnitIsConnected UnitIsConnected = function() return false end for _ = 1, 29 do C.Look() end assert(C.name) C.Look() assert(not C.name) UnitIsConnected = online
    -- the whole view says more than the compact one, even if all are at the same step
    do
        G = GF.GroupWindow local member = P.members[1] local before, tasks, place = member.experience, member.goal.tasks, member.place
        member.experience = { share = 0.25, rested = 0 } member.goal.tasks = { { kind = "a", id = quest }, { kind = "t", id = quest } }
        local shown = function() local t = {} for _, row in ipairs(G.rows) do if row:IsShown() then t[#t + 1] = row.text.text end end return table.concat(t, "|") end
        GF.Settings.Set("partyView", "full") G.Read() local whole, height = shown(), G.frame:GetHeight()
        assert(whole:find(L.PARTY_RISE:format(75, member.level + 1), 1, true) and whole:find(GF.Sync.TaskText({ kind = "t", id = quest }), 1, true), whole)
        spots.Bob = { wx = 0, wy = 0, instance = 1 } spots.Ann = { wx = 0, wy = 324, instance = 1 } G.Read() assert(shown():find(L.PARTY_AWAY:format(L.YARDS:format(320)), 1, true), shown())
        spots.Ann = { wx = 0, wy = 3, instance = 1 } G.Read() assert(shown():find(L.PARTY_NEAR, 1, true)) spots.Ann = { wx = 0, wy = 3, instance = 2 } G.Read() assert(not shown():find(L.PARTY_NEAR, 1, true))
        GF.Settings.Set("partyView", "compact") assert(G.frame:GetHeight() < height - 20, "no difference") GF.Settings.Set("partyView", "full")
        member.experience, member.goal.tasks, member.place = before, tasks, place
    end
    -- never too high: four others with much to say
    do
        be(bob) G = GF.GroupWindow local real, place, leader, problems = P.members, GF.Sync.place, GF.Sync.leader, GF.Sync.problems
        P.members = {} for i = 1, 4 do P.members[i] = { name = "Name " .. i, shown = "Name" .. i, unit = "party1", class = "MAGE", level = 40, hasAddon = true, tasks = 1, tasksDone = 0,
            place = { guide = "bb", step = 1, total = 9 }, problems = { "q1", "q2", "q3" }, experience = { share = 0.5, rested = 0 } } end
        GF.Sync.leader, GF.Sync.place, GF.Sync.problems = "Name 1", { guide = "bb", step = 1, total = 9 }, { "q1", "q2", "q3" }
        local guideRef = GF.Sync.GuideRef GF.Sync.GuideRef = function() return {} end
        G.signature = nil G.Read() assert(G.frame:GetHeight() <= 350, "too high: " .. G.frame:GetHeight())
        local heads, told = 0, false for _, row in ipairs(G.rows) do if row:IsShown() and row.badge:IsShown() then heads = heads + 1 told = told or tContains(row.about, GF.Sync.Describe("q1")) row.scripts.OnEnter(row) row.scripts.OnLeave(row) end end
        assert(heads == 4 and told, "what is left out is told nowhere")
        -- three views: each lower than the one before, everybody in each of them, and the menu by a right click
        local heights = {} for _, view in ipairs({ "full", "compact", "ultra" }) do
            GF.Settings.Set("partyView", view) heights[#heights + 1] = G.frame:GetHeight()
            local names, notes = 0, 0 for _, row in ipairs(G.rows) do if row:IsShown() and row.badge:IsShown() then names = names + 1 notes = notes + (row.note:IsShown() and 1 or 0) row.scripts.OnEnter(row) row.scripts.OnLeave(row) end end
            assert(names == 4 and notes == (view == "ultra" and 0 or 4), view) assert(G.frame.title:IsShown() == (view ~= "ultra") and G.cards[1]:IsShown() == (view ~= "ultra"))
        end
        assert(G.frame.tab:IsShown() and G.frame.tab.side) G.frame.tab.button.scripts.OnEnter(G.frame.tab.button) G.frame.tab.button.scripts.OnLeave(G.frame.tab.button) G.frame.tab.button.scripts.OnClick(G.frame.tab.button) assert(G.menu.shade:IsShown()) G.menu:Hide()
        assert(heights[1] >= heights[2] and heights[2] > heights[3] and heights[3] <= 160, table.concat(heights, " "))
        G.rows[1].scripts.OnClick(G.rows[1], "RightButton") assert(G.menu.shade:IsShown() and #G.menu.rows == 5) G.menu.rows[3].onClick() assert(GF.Settings.Get("partyView") == "full" and G.frame.title:IsShown() and not G.frame.tab:IsShown()) G.menu:Hide()
        P.members = { P.members[2] } GF.Sync.leader = "Somebody" G.signature = nil G.Read() local all = 0 for _, row in ipairs(G.rows) do all = all + (row:IsShown() and 1 or 0) end assert(all > 4, "leaves out although there is room")
        -- how much of each thing a member has, named here; without that the sum
        do
            local L, Orders, FindPlace, member = GF.L, GF.QuestData.Orders, A.FindPlace, P.members[1] local name, had = member.name, { member.goal, member.have, member.need, member.place, member.company, member.answer }
            GF.QuestData.Orders = function(id) return id == 77 and { { name = "Claws" }, { name = "Teeth" } } or {} end
            assert(GF.QuestData.ObjectiveIn(77, "Teeth: 1/2") == 2 and GF.QuestData.ObjectiveIn(77, "Eyes: 1/2") == nil)
            A.FindPlace = function() return { ahead = 0, isSame = true, text = "Kill Rex. Loot them for their Claws", brief = "Claws, Teeth" } end
            member.place, member.company, member.answer, member.have, member.need = member.place or { step = 1, total = 2, guide = "aa" }, nil, nil, 14, 16
            member.goal = { tasks = { { kind = "c", id = 77 }, { kind = "c", id = 78 } } }
            local function head() for i, line in ipairs(G.Lines()) do if line.member == member then return line, G.Lines()[i + 1] end end end
            local function note() return GF.Theme.WithoutColors(head().note) end
            W.Receive(name, "C1:1:1:77,1,8,8;77,2,6,8") assert(note() == "6/8 Teeth\n8/8 Claws", note())
            GF.Settings.Set("partyView", "compact") G.signature = nil G.Read() local isOne = false for _, row in ipairs(G.rows) do isOne = isOne or row:IsShown() and GF.Theme.WithoutColors(row.note.text or "") == "6/8 Teeth, 8/8 Claws" end assert(isOne, "one line in the compact view") GF.Settings.Set("partyView", "full") assert(head().about[1]:find("Loot them", 1, true))
            local finish = 0 for _, line in ipairs(G.Lines()) do if line.icon == "objective" then finish = finish + 1 end end assert(finish == 1, "a counted quest is told twice")
            for _, bad in ipairs({ "-", "", "77,1", "x,1,2,3", "77,9,1,2", "99,1,1,2" }) do W.Receive(name, "C1:1:1:" .. bad) assert(note() == "14/16  Claws, Teeth", bad .. note()) end
            GF.QuestData.Orders, A.FindPlace = Orders, FindPlace member.goal, member.have, member.need, member.place, member.company, member.answer = unpack(had, 1, 6)
            member.counts = nil
        end
        -- grows upwards: the lower edge stands still, also of a place from before, and beside the step window it gets no own place
        do
            local F, S, SW, floating = G.frame, GF.Settings, GF.StepWindow, GuideFusionDB.floating
            local steps, view = SW.frame, S.Get("partyView")
            assert(S.Get("partyGrow") == "growUp", "the default")
            GuideFusionDB.floating = { party = { "TOPLEFT", "BOTTOMLEFT", 300, 500 } }
            S.Set("partyGrow", "growDown") S.Set("partyView", "compact") F.growsUp = false F:ClearAllPoints() F:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", 300, 500) G.Refresh()
            local low = F:GetHeight() S.Set("partyView", "full") assert(F:GetHeight() > low and F:GetTop() == 500)
            S.Set("partyGrow", "growUp") local bottom = F:GetBottom() assert(math.abs(F:GetTop() - 500) < 0.01 and GuideFusionDB.floating.party[1] == "BOTTOMLEFT")
            S.Set("partyView", "compact") assert(math.abs(F:GetBottom() - bottom) < 0.01 and F:GetTop() < 500)
            GuideFusionDB.floating = {}
            if not SW.frame then SW.Create() end SW.Read() SW.frame:Show()
            local function apart(edge) return math.abs(F[edge](F) * F:GetEffectiveScale() - SW.frame[edge](SW.frame) * SW.frame:GetEffectiveScale()) end
            GF.Floating.Reset(F) G.Refresh() assert(apart("GetBottom") < 0.01 and not GF.Floating.HasPlace(F))
            S.Set("partyGrow", "growDown") G.Refresh() assert(apart("GetTop") < 0.01 and not GF.Floating.HasPlace(F))
            S.Set("partyGrow", "growUp") if not steps then SW.frame:Hide() SW.frame = nil end GuideFusionDB.floating = floating S.Set("partyView", view)
        end
        -- text of another size: larger in a wider window, smaller in the same
        do
            local sizes, texts = {}, { G.rows[1].text, G.rows[1].side, G.rows[1].note }
            for _, view in ipairs({ "full", "compact", "ultra" }) do
                GF.Settings.Set("partyView", view) GF.Settings.Set("partyText", 100) G.signature = nil G.Read() local width, height = G.frame:GetWidth(), G.frame:GetHeight()
                for _, text in ipairs(texts) do text.SetFont = function(t, _, size) sizes[t] = size end end
                G.signature = nil G.Read() local before = { sizes[texts[1]], sizes[texts[2]] }
                GF.Settings.Set("partyText", 150) assert(math.abs(sizes[texts[1]] - before[1] * 1.5) < 0.01 and math.abs(sizes[texts[2]] - before[2] * 1.5) < 0.01, view)
                assert(math.abs(G.frame:GetWidth() - width * 1.5) < 0.01 and G.frame:GetHeight() >= height, view)
                GF.Settings.Set("partyText", 80) assert(math.abs(sizes[texts[1]] - before[1] * 0.8) < 0.01 and G.frame:GetWidth() == width and G.frame:GetHeight() <= height, view)
            end
            for _, text in ipairs(texts) do text.SetFont = nil end
            GF.Settings.Set("partyText", 100) GF.Settings.Set("partyView", "full")
        end
        GF.Sync.GuideRef = guideRef P.members, GF.Sync.place, GF.Sync.leader, GF.Sync.problems = real, place, leader, problems G.signature = nil G.Read()
    end
    for _, who in ipairs({ ann, bob }) do be(who) local s = saved[who] GF.Trip.PlayerPoint, GF.Trip.OwnGoal, GF.World.Library, A.CurrentTasks, A.FindPlace, A.Place = unpack(s) end
    print("  company: ok")
end
be(ann)
-- a stranger, or somebody who keeps to themselves
W.Receive("Eve Moor", "H1:1:1:1;60;1;0") assert(#P.members == 1) W.Receive("Bob Vale", "Z1:1:1:") W.Receive("Bob Vale", "R1:9999:3:x") W.Receive("Bob Vale", "S1:1:1:%%%")
GF.Settings.Set("partyShare", false) P.Tell() talk() be(bob) assert(P.members[1].place == nil) GF.Settings.Set("partyShare", true)
-- the weakest decides what is still worth it
be(ann) assert(R.LowestLevel() == 15) inGroup = false P.OnEvent("GROUP_ROSTER_UPDATE") assert(R.LowestLevel() == nil and #P.members == 0) inGroup = true
assert(longest <= 255)
print("  group: ok")

-- The group window rests with the guide, unless the player wants to keep it.
do
    local G, S, SW = GF.GroupWindow, GF.Settings, GF.StepWindow
    local real, members = SW.isSmall, GF.Party.members
    GF.Party.members = { { name = "Eins A", shown = "Eins", class = "MAGE", level = 20, hasAddon = true, tasks = 0, tasksDone = 0, problems = {} } }
    if not G.frame then G.Create() end
    assert(S.Get("partyPause") == true)
    SW.isSmall = false G.Read() assert(G.frame:IsShown())
    SW.isSmall = true G.Read() assert(not G.frame:IsShown(), "shown while paused")
    S.Set("partyPause", false) G.Read() assert(G.frame:IsShown(), "should stay")
    S.Set("partyPause", true) SW.isSmall = real GF.Party.members = members G.Read()
end

-- The setup: comes once to new players, waits for the end of a fight, reopens on demand.
do
    local U, S, A = GF.Setup, GF.Settings, C_AddOns
    local loaded, info, enable, reload = rawget(A, "IsAddOnLoaded"), rawget(A, "GetAddOnInfo"), rawget(A, "EnableAddOn"), ReloadUI
    local states, enabled, reloads = { QuestieDB = "on", RXPGuides = "on", Polestar = "DISABLED", Polestar_Guides = "DEP_DISABLED" }, {}, 0
    A.IsAddOnLoaded = function(name) return states[name] == "on" end
    A.GetAddOnInfo = function(name) if not states[name] then return nil end return name, name, "", false, states[name] end
    A.EnableAddOn = function(name) enabled[name] = true end
    ReloadUI = function() reloads = reloads + 1 end
    assert(U.StateOf(U.ADDONS[1]) == "on" and U.StateOf(U.ADDONS[3]) == "off" and U.StateOf(U.ADDONS[4]) == "missing")
    states.Polestar_Guides = nil assert(U.StateOf(U.ADDONS[3]) == "missing") states.Polestar_Guides = "DISABLED"
    -- switched on in the middle of the game it cannot be loaded yet, which is no fault
    for _, reason in ipairs({ "NOT_DEMAND_LOADED", "DEP_DEMAND_LOADED", "DEP_LOADABLE" }) do
        states.Polestar_Guides = reason assert(U.StateOf(U.ADDONS[3]) == "off", reason)
    end
    states.Polestar_Guides = "DEP_INTERFACE_VERSION" assert(U.StateOf(U.ADDONS[3]) == "blocked") states.Polestar_Guides = "DISABLED"
    states.QuestieDB = "INTERFACE_VERSION" assert(U.StateOf(U.ADDONS[1]) == "blocked") states.QuestieDB = "on"

    -- the settings tell the same, without the setup ever having been open
    do
        assert(not U.frame, "too late to test this")
        local page = CreateFrame("Frame", nil, UIParent) page:SetSize(600, 500)
        local refreshers, from = {}, #ALL_FRAMES
        assert(U.AddStates(page, 600, 0, refreshers) > 150 and #refreshers == #U.ADDONS)
        for _, refresh in ipairs(refreshers) do refresh() end
        local switch, said = nil, {}
        for i = from + 1, #ALL_FRAMES do local f = ALL_FRAMES[i] if rawget(f, "SetLabel") and f:IsShown() then assert(not switch, "two are off") switch = f end end
        assert(switch, "nothing to switch on") switch:Click()
        assert(enabled.Polestar and U.enabled.polestar and U.needsReload and not switch:IsShown() and reloads == 0)
        U.enabled, U.needsReload = nil, false for name in pairs(enabled) do enabled[name] = nil end
    end
    -- once for everyone, also after an update from 0.35.0
    GuideFusionDB.setup = "done" assert(U.IsWanted()) GuideFusionDB.setup = nil assert(U.IsWanted())
    MOCK_COMBAT = true U.OnLogin() table.remove(TIMERS)() assert(not (U.frame and U.frame:IsShown()), "in the way of a fight")
    MOCK_COMBAT = false RunTimers() assert(U.frame and U.frame:IsShown() and U.page == 1)
    assert(not U.frame.back:IsShown() and U.frame.skip:IsShown())
    assert(U.LogoOf(U.ADDONS[2]) and U.LogoOf(U.ADDONS[4]) == nil)
    assert(U.frame:GetFrameStrata() == "FULLSCREEN_DIALOG" and U.frame.cover:GetFrameLevel() < U.frame:GetFrameLevel())
    local onEvent = U.frame.scripts.OnEvent
    onEvent(U.frame, "PLAYER_REGEN_DISABLED") assert(not U.frame:IsShown())
    onEvent(U.frame, "PLAYER_REGEN_ENABLED") assert(U.frame:IsShown())
    for i = 2, #U.PAGES do U.frame.next:Click() assert(U.page == i and U.contents[i]:IsShown() and not U.contents[i - 1]:IsShown()) end
    assert(U.frame.next.label:GetText() == GF.L.SETUP_DONE and not U.frame.skip:IsShown())
    for _, view in ipairs({ "ultra", "compact", "full" }) do S.Set("trackerView", view) S.Set("partyView", view) end
    S.Set("arrowStyle", "simple") U.Refresh() S.Set("arrowStyle", "crystal") U.Refresh()
    U.frame.back:Click() assert(U.page == #U.PAGES - 1)
    U.Finish(false) assert(not U.IsWanted() and not U.frame:IsShown() and reloads == 0)

    U.Open() assert(U.frame:IsShown() and U.page == 1)
    U.Enable(U.ADDONS[3]) assert(enabled.Polestar and enabled.Polestar_Guides and not enabled.Polestar_Guides_Horde and U.needsReload)
    U.ShowPage(#U.PAGES) assert(U.frame.next.label:GetText() == GF.L.SETUP_RELOAD)
    -- only a secure button may reload, and only there
    assert(U.reload:IsShown() and U.reload:GetAttribute("type") == "macro" and U.reload:GetAttribute("macrotext") == "/reload")
    GuideFusionDB.setup = nil U.reload.scripts.PreClick(U.reload) assert(not U.IsWanted())
    U.ShowPage(1) assert(not U.reload:IsShown())
    U.frame:Hide() MOCK_COMBAT = true U.Open() assert(not U.frame:IsShown() and U.isAside) MOCK_COMBAT = false
    onEvent(U.frame, "PLAYER_REGEN_ENABLED") assert(U.frame:IsShown() and U.page == 1)
    -- The guides are read meanwhile, in steps; closing stops it.
    U.frame:Hide() RunTimers()
    local index, status = GuideFusionDB.dungeons, U.frame.status
    local total = #GF.Sources.GetGuides() assert(total > 1)
    GuideFusionDB.dungeons = nil U.Open()
    assert(U.isChecking and status.bar:IsShown() and status.text:GetText() == GF.L.SETUP_CHECKING:format(total - #GF.DungeonIndex.Pending(GF.Sources.GetGuides()), total))
    U.frame:Hide() assert(not U.isChecking) RunTimers() assert(GuideFusionDB.dungeons == nil, "read on after closing")
    U.Open() RunTimers()
    assert(not U.isChecking and not status.bar:IsShown() and status.icon:IsShown() and status.text:GetText() == GF.L.SETUP_CHECKED:format(total))
    assert(next(GuideFusionDB.dungeons) and #GF.DungeonIndex.Pending(GF.Sources.GetGuides()) == 0)
    local getGuides = GF.Sources.GetGuides
    GF.Sources.GetGuides = function() return {} end U.Check() assert(status.text:GetText() == GF.L.SETUP_NO_GUIDES)
    GF.Sources.GetGuides, GuideFusionDB.dungeons = getGuides, index

    U.frame.close:Click() assert(reloads == 0 and not U.frame:IsShown())
    U.Open() U.Finish(true) assert(reloads == 0, "blocked by the game")
    U.needsReload, U.enabled = false, nil
    A.IsAddOnLoaded, A.GetAddOnInfo, A.EnableAddOn, ReloadUI = loaded, info, enable, reload
end
