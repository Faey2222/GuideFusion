-- A whole guide without picking one: complete, possible, up to the last level.
local I, R, Q, A, C = GF.Ideal, GF.Routes, GF.QuestData, GF.RouteAdapter, GF.Composer
local source = GF.Sources.Get("restedxp")
DONE, LOG = {}, {}
RXPNS.IsOnQuest = function(id) return LOG[id] end
RXPNS.IsQuestTurnedIn = function(id) return DONE[id] end
RXPNS.IsQuestComplete = function() return false end
function UnitXP() return 0 end
function UnitXPMax() return C.Needed(PLAYER.level) end
local loaded
RXPNS.SaveGuideProgress = function(guide, step) RXPCData.guideProgress[guide.key] = { step = step, stepId = guide.steps[step].stepId } end
RXPNS.GetGuideProgress = function(guide) local p = RXPCData.guideProgress[(guide or RXPNS.currentGuide).key] return p and p.step or 1, p and p.stepId end
RXPNS.LoadGuide = function(_, guide) loaded = guide RXPNS.currentGuide = RXPNS.ProcessGuideTable(guide) end

---@return table route
local function create(wish)
    local route, clock, frames = nil, PY_CLOCK(), 0
    I.Create(wish, function(text, done, total)
        assert(type(text) == "string" and done <= total, ("%s %s/%s"):format(tostring(text), done, total))
        frames = frames + 1
    end, function(r, err) route = assert(r, err) end)
    RunTimers()
    local kinds = { quests = 0, own = 0, grind = 0 }
    for _, e in ipairs(route.entries) do
        kinds.quests = kinds.quests + #e.step.turnins
        kinds.grind = kinds.grind + (e.step.grindTo and 1 or 0)
    end
    print(("  %s: %d chapters, %d steps, %d quests, %d level steps, %.1f s in %d frames"):format(route.name,
        #route.chapterNames, #route.entries, kinds.quests, kinds.grind, (PY_CLOCK() - clock) / 1000, frames))
    return route
end

--- Every quest is accepted once and turned in later, after everything it needs.
local function check(route, target)
    local accepted, turned, level = {}, {}, PLAYER.level
    local reach = 0
    for i, name in ipairs(route.chapterNames) do
        local low, high = name:match("^(%d+)%-(%d+) ")
        assert(low, "no levels: " .. name)
        reach = math.max(reach, tonumber(high))
    end
    assert(reach >= target, "ends at " .. reach)
    for i, e in ipairs(route.entries) do
        local step = e.step
        if step.grindTo then level = math.max(level, step.grindTo) end
        for _, id in ipairs(step.accepts) do
            if not (e.without and e.without[id]) then
                -- a finished guide may offer one twice in a row, but no other chapter does again
                assert(not turned[id] or route.entries[turned[id]].step.chapter == step.chapter, "accepted again: " .. id)
                accepted[id] = accepted[id] or i
            end
        end
        for _, id in ipairs(step.turnins) do
            if not (e.without and e.without[id]) then turned[id] = turned[id] or i end
        end
    end
    return accepted, turned
end

local pure = create({ target = 60, dungeons = {}, guides = false })
-- what RestedXP gets says what to do in every step
do
    A.Register(pure)
    local told, prefix = 0, "GuideFusion: "
    for index, guide in pairs(RXPNS.guides) do if type(index) == "string" and guide.group == prefix .. pure.name then
        for i, step in ipairs(guide.steps) do
            local says for _, e in ipairs(step.elements) do if e.tag ~= "complete" and type(e.text) == "string" and strtrim(e.text) ~= "" then says = says or e.text end end
            assert(says, ("%s step %d has no instruction"):format(guide.name, i))
            if step.elements[#step.elements].tag == "complete" or says:find("^Kill") then told = told + 1 if told <= 4 then print("  " .. says) end end
        end
    end end
    assert(told > 20, told)
    -- the mark of our own orders survives RestedXP's filter
    local marked = 0
    for index, guide in pairs(RXPNS.guides) do if type(index) == "string" and guide.group == prefix .. pure.name then
        for _, step in ipairs(RXPNS.ProcessGuideTable(guide).steps) do for _, e in ipairs(step.elements) do marked = marked + (e.isOrder and 1 or 0) end end
    end end
    assert(marked > 20, marked)
    for _, e in ipairs(pure.entries) do for _, x in ipairs(e.step.raw.elements) do assert(not x.isOrder, "the stored step was changed") end end
    -- what the sections bring fits the levels they are made for
    local P, sum = GF.Progress, 0
    for _, ref in ipairs(source.GetGuides()) do if ref.group == prefix .. pure.name then
        local chapter = source.ReadChapter(ref) 
        local low, high = ref.name:match("^(%d+)%-(%d+)")
        local gain, from = P.Estimate(ref, chapter.questIds, chapter.goals)
        assert(gain and gain >= 0 and gain < high - low + 2.5 and from >= tonumber(low), ("%s brings %s"):format(ref.name, tostring(gain))) sum = sum + gain
        -- what is turned in already brings nothing any more
        for _, id in ipairs(chapter.questIds) do DONE[id] = true end
        local rest = P.Estimate(ref, chapter.questIds, {}) assert(rest < 0.001 and not GF.Theme.LevelGain(rest)) DONE = {}
    end end
    assert(sum > (60 - PLAYER.level) * 0.6 and sum < (60 - PLAYER.level) * 1.5, sum) print(("  sections add up to %.1f levels of %d"):format(sum, 60 - PLAYER.level))
    -- far above the guide next to nothing is left, at the last level nothing
    local quests = {} for i = 1, 20 do quests[i] = { xp = 500, level = 10, kills = 10 } end
    assert(C.LevelAfter(quests, {}, 10, 1) > 11 and C.LevelAfter(quests, {}, 40, 1) < 40.1 and C.LevelAfter(quests, {}, 60, 1) == 60)
    assert(C.LevelAfter({}, { [0] = 12 }, 10.5, 1) == 12 and C.LevelAfter({}, { [0] = 9 }, 10.5, 1) == 10.5)
    assert(GF.Theme.LevelGain(2.34) == "+2.3 levels" and not GF.Theme.LevelGain(0.02))
    A.Unregister(pure)
end
local accepted, turned = check(pure, 60)
local level = PLAYER.level
for i, e in ipairs(pure.entries) do
    if e.step.grindTo then level = math.max(level, e.step.grindTo) end
    for _, id in ipairs(e.step.accepts) do
        assert(turned[id] and turned[id] > i, "never turned in: " .. id)
        assert(Q.RequiredLevel(id) <= level, ("%d needs level %d, reached %d"):format(id, Q.RequiredLevel(id), level))
        assert(Q.IsForPlayer(id) and not DONE[id])
        for _, group in ipairs(Q.Prerequisites(id)) do
            local isMet = false
            for _, needed in ipairs(group) do isMet = isMet or DONE[needed] or turned[needed] and turned[needed] < i end
            assert(isMet, "comes before its prerequisite: " .. id)
        end
    end
end
for i, name in ipairs(pure.chapterNames) do if i <= 12 or i > #pure.chapterNames - 6 then print("    " .. name) end end

local mixed = create({ target = 60, dungeons = {}, guides = true })
check(mixed, 60)
local fromGuides, names = 0, {}
for _, ref in ipairs(source.GetGuides()) do names[ref.name] = true end
for i, name in ipairs(mixed.chapterNames) do if names[name] then fromGuides = fromGuides + 1 print("    guide: " .. name) end end
if PLAYER.level < 20 then assert(fromGuides > 0, "no guide used") end

local function picks(target, wanted) local list = {} for _, o in ipairs(I.Dungeons(PLAYER.level, target)) do list[o.tag] = wanted == nil or wanted(o) end for tag, isOn in pairs(list) do if not isOn then list[tag] = nil end end return list end
local near = create({ target = PLAYER.level + 10, dungeons = picks(PLAYER.level + 10), guides = true })
check(near, PLAYER.level + 10)
assert(#near.steps < #mixed.steps and (PLAYER.level < 5 or #near.dungeons > 0 or next(near.options.dungeons)))

-- exactly the picked dungeons are visited, whatever the guides offer
do
    local offers = I.Dungeons(PLAYER.level, 60) assert(#offers >= 5)
    local usual, strange = 0, 0 for _, o in ipairs(offers) do assert(o.high > PLAYER.level and o.name ~= "") if o.isUsual then usual = usual + 1 else strange = strange + 1 end end
    assert(usual > strange) for _, o in ipairs(I.Dungeons(PLAYER.level, PLAYER.level + 5)) do assert(o.low < PLAYER.level + 5) end
    for _, useGuides in ipairs({ true, false }) do
        local wanted, n = {}, 0 for i, o in ipairs(offers) do if i % 2 == 1 and n < 3 then wanted[o.tag] = true n = n + 1 end end
        local route, got = create({ target = 60, dungeons = wanted, guides = useGuides }), {}
        for _, d in ipairs(Q.Dungeons()) do if tContains(route.dungeons, d.area) then got[d.tag] = true end end
        for tag in pairs(route.options.dungeons) do got[tag] = true end
        for tag in pairs(got) do assert(wanted[tag], "not picked: " .. tag) end
        local visited = {} for i, name in ipairs(route.chapterNames) do for _, ref in ipairs(source.GetGuides()) do local info = GF.DungeonIndex.Get(ref) if ref.name == name and info then for _, v in ipairs(info.visited) do visited[v] = true end end end end
        for tag in pairs(wanted) do assert(got[tag] or visited[A.DungeonName(tag)], "left out: " .. tag) end
    end
end

-- planned from scratch, but with what the guides know
do
    local thread = coroutine.wrap(function() return GF.Lore.Read(PLAYER.level, 60, false, function() end) end)
    local lore = thread()
    local known, total, doubtful, fromGuides, tips = 0, 0, 0, 0, 0
    for _, e in ipairs(pure.entries) do
        for _, id in ipairs(e.step.accepts) do
            local lv = Q.Level(id) total = total + 1
            if lore.quests[id] then known = known + 1 elseif lore.levels[lv] then doubtful = doubtful + 1 end
        end
        assert(not e.step.isGroup and not e.step.dungeon and not e.step.after)
        for _, x in ipairs(e.step.raw.elements) do if type(x.text) == "string" and x.text:find("RXP_") then fromGuides = fromGuides + 1 break end end
    end
    local pages, groups = 0, 0 for _ in pairs(lore.steps) do pages = pages + 1 end for _ in pairs(lore.group) do groups = groups + 1 end
    print(("  from guides: %d of %d quests, %d others at the same levels, %d steps with their text, %d usable, %d for groups"):format(known, total, doubtful, fromGuides, pages, groups))
    if PLAYER.level < 20 then assert(known > 5 and fromGuides > 5) end
    -- the steps are copies, the guides stay as they are
    for key, steps in pairs(lore.steps) do
        local id = tonumber(key:match("^accept(%d+)$"))
        if id then
            local got = GF.Lore.StepsFor(lore, { kind = "accept", quests = { { id = id } }, level = 5 })
            assert(#got == 1 and got[1] ~= steps[1] and got[1].raw ~= steps[1].raw and got[1].level == 5 and not got[1].raw.completewith)
        end
    end
    assert(not GF.Lore.StepsFor(lore, { kind = "grind", quests = {}, level = 5 }))
end

-- group quests only if wanted, no long collecting in a group
do
    local P, facts = GF.QuestPool, A.Facts()
    local function read(wish) local l, by = coroutine.wrap(function() return P.Read(facts, wish, function() end) end)(), {} for _, q in ipairs(l) do by[q.id] = q end return by, #l end
    local alone, n1 = read({ party = 1, groupQuests = false, skipCollect = false })
    local group, n2 = read({ party = 1, groupQuests = true, skipCollect = false })
    local party, n3 = read({ party = 3, groupQuests = true, skipCollect = true })
    print(("  quests alone %d, with group quests %d, without collecting %d"):format(n1, n2, n3)) assert(n2 > n1 + 20 and n3 < n2)
    for id, q in pairs(alone) do assert(group[id] and not q.isGroup and not group[id].isGroup) end
    local cheaper = 0 for id, q in pairs(party) do assert(not P.IsLongCollecting(id) and q.kills <= group[id].kills) if q.kills < group[id].kills then cheaper = cheaper + 1 end end assert(cheaper > 50)
    local withGroup = create({ target = 60, dungeons = {}, guides = false, isParty = true, groupQuests = true, skipCollect = true })
    check(withGroup, 60)
    local some = 0 for id in pairs(R.QuestsIn(withGroup)) do assert(not P.IsLongCollecting(id), id) if group[id] and group[id].isGroup then some = some + 1 end end assert(some > 5, some)
    for id in pairs(R.QuestsIn(pure)) do assert(not (group[id] and group[id].isGroup), id) end
    print("  group quests in the guide: " .. some)
    -- finished guides: their own marks count, and collecting goes there as well
    local both = create({ target = 60, dungeons = {}, guides = true, isParty = true, groupQuests = true, skipCollect = true })
    for _, s in ipairs(both.steps) do assert(not s.isSolo) end for _, s in ipairs(mixed.steps) do assert(not s.isGroup) end
    for id in pairs(R.QuestsIn(both)) do assert(not P.IsLongCollecting(id), id) end
    local marked = 0 for _, s in ipairs(both.steps) do marked = marked + (s.isGroup and 1 or 0) end print("  group steps of the guides: " .. marked) if PLAYER.level == 17 then assert(marked > 0) end
    -- RestedXP must not filter them again
    RXPNS.settings.profile.enableGroupQuests = false A.Register(both)
    for index, guide in pairs(RXPNS.guides) do if type(index) == "string" and guide.gfroute == both.id then for _, s in ipairs(guide.steps) do assert(not s.group and not s.solo) end end end A.Unregister(both)
    assert(I.PartySize() == 3)
end

-- what is done or picked up already changes the guide
local first for _, e in ipairs(pure.entries) do first = first or e.step.accepts[1] end
LOG[first] = true
local again = create({ target = PLAYER.level + 3, dungeons = {}, guides = false })
for _, e in ipairs(again.entries) do assert(not tContains(e.step.accepts, first), "accepts what is in the log") end
LOG = {} DONE[first] = true
again = create({ target = PLAYER.level + 3, dungeons = {}, guides = false })
assert(not R.QuestsIn(again)[first]) DONE = {}

-- the preview, saving, starting and restoring work with something this long
local clock = PY_CLOCK()
local chapters = A.Preview(pure) assert(#chapters == #pure.chapterNames)
local journey = GF.Journey.Build(chapters, GF.Geo.MapName) assert(#journey.nodes > 500)
print(("  preview %.2f s, %d places"):format((PY_CLOCK() - clock) / 1000, #journey.nodes)) clock = PY_CLOCK()
local t = PY_CLOCK() local text = GF.Vault.Lock(pure, A.StoreOptions()) print(("  locked %.2f s"):format((PY_CLOCK() - t) / 1000)) t = PY_CLOCK() A.Register(pure) print(("  registered %.2f s"):format((PY_CLOCK() - t) / 1000))
assert(R.Start(pure)) assert(loaded and loaded.gfroute == pure.id and A.Progress() == pure.id)
print(("  saved and started %.2f s, %d bytes"):format((PY_CLOCK() - clock) / 1000, #GuideFusionRoutes.list[pure.id].data))
local restored = assert(R.Load(pure.id)) assert(#restored.entries == #pure.entries and restored.isComposed and restored.reach == 60)
-- a level up keeps the place
local place = pure.entries[40].step.uid
A.Activate(pure, place) assert(select(2, A.Progress()) == place)
PLAYER.level = PLAYER.level + 1 clock = PY_CLOCK()
R.Replan(pure) print(("  adapted to the next level in %.2f s"):format((PY_CLOCK() - clock) / 1000))
assert(pure.entries[40].step.uid == place) PLAYER.level = PLAYER.level - 1
R.Delete(pure) assert(not R.list[pure.id])

-- stopped on the way: nothing comes any more
local isDone I.Create({ target = 60, dungeons = {}, guides = false }, function() I.Cancel() end, function() isDone = true end) RunTimers() assert(not isDone)

-- the page in the window
GuideFusion_Toggle() RunTimers()
local W = GF.MainWindow
W:OpenIdeal() RunTimers()
assert(W:IsIdealPage() and W.startButton:IsShown() and not W.levelFilter.frame:IsShown() and not W.wishTabs.frame:IsShown() and not W.adaptButton:IsShown())
local function row(text) for _, r in ipairs(W.list.rows) do if r.text == text then return r end end end
local marked = 0 for _, r in ipairs(W.list.rows) do if r.icon == "dot" then marked = marked + 1 end end assert(marked == 2)
-- the goal: one handle, at first at the last level
local G = W.goalSlider assert(W:IdealTarget() == 60 and G.to == 60 and G.frame:IsShown() and not G.handles.from.disc:IsShown() and not G.cross:IsShown())
MOCK_X = G.bar:GetLeft() + G:Position(PLAYER.level + 10) G.bar.scripts.OnMouseDown(G.bar, "LeftButton") G.bar.scripts.OnMouseUp(G.bar)
assert(W:IdealTarget() == PLAYER.level + 10 and G.frame:IsShown() and W.pageNote:GetText():find(tostring(PLAYER.level + 10)))
MOCK_X = G.bar:GetLeft() G.bar.scripts.OnMouseDown(G.bar, "LeftButton") G.bar.scripts.OnMouseUp(G.bar) assert(W:IdealTarget() == PLAYER.level + 1) MOCK_X = 0
G:Move("to", 60) G:Apply() assert(W:IdealTarget() == 60)
-- the meaning of the base is written below the picked answer
assert(row(GF.L.IDEAL_MIXED_NOTE:format("RestedXP")).isHint and not row(GF.L.IDEAL_PURE_NOTE:format("RestedXP"))) row(GF.L.IDEAL_PURE).onClick() assert(row(GF.L.IDEAL_PURE_NOTE:format("RestedXP")) and not row(GF.L.IDEAL_MIXED_NOTE:format("RestedXP"))) row(GF.L.IDEAL_MIXED).onClick()
-- group: playing together switches the rest, which can be changed
assert(row(GF.L.IDEAL_PARTY).icon == "box" and row(GF.L.IDEAL_GROUP_QUESTS).icon == "box" and not row(GF.L.IDEAL_SKIP_COLLECT))
row(GF.L.IDEAL_GROUP_QUESTS).onClick() assert(W.ideal.groupQuests and not W.ideal.isParty) row(GF.L.IDEAL_PARTY).onClick()
assert(W.ideal.isParty and W.ideal.groupQuests and W.ideal.skipCollect and row(GF.L.IDEAL_SKIP_COLLECT).icon == "box-on")
row(GF.L.IDEAL_SKIP_COLLECT).onClick() assert(not W.ideal.skipCollect and W.ideal.isParty) row(GF.L.IDEAL_PARTY).onClick() assert(not W.ideal.groupQuests and not row(GF.L.IDEAL_SKIP_COLLECT))
-- dungeons: usual ones first, all at once, one by one
do
    local function count() local n = 0 for _ in pairs(W:IdealDungeons()) do n = n + 1 end return n end
    local offers, usual = I.Dungeons(PLAYER.level, 60), 0 for _, o in ipairs(offers) do usual = usual + (o.isUsual and 1 or 0) end
    assert(count() == 0 and not row(GF.L.DUNGEONS_ALL)) row(GF.L.WITH_DUNGEONS).onClick() assert(count() == usual)
    row(GF.L.DUNGEONS_ALL).onClick() assert(count() == #offers and row(GF.L.DUNGEONS_ALL).icon == "dot")
    row(offers[1].name).onClick() assert(count() == #offers - 1 and row(GF.L.DUNGEONS_ALL).icon == "ring" and row(offers[1].name).icon == "box")
    for i = 2, #offers do row(offers[i].name).onClick() end assert(count() == 0 and row(GF.L.IDEAL_NO_DUNGEON))
    row(GF.L.DUNGEONS_USUAL:format(PLAYER.faction)).onClick() assert(count() == usual)
    W.list:ScrollTo(99) assert(not G.frame:IsShown()) W.list:ScrollTo(0) assert(G.frame:IsShown())
end
W:ShowCategory("all") assert(not G.frame:IsShown(), "the goal stays in other lists") W:ShowCategory("ideal") assert(G.frame:IsShown())
G:Move("to", PLAYER.level + 10) G:Apply()
W.startButton:Click() assert(W.isCreating and not W.startButton:IsShown()) RunTimers()
assert(not W.isCreating and W.panel.route and W.panel.route.isComposed and W.area == "route" and W.panel.isDirty)
W.backButton:Click() assert(W.panel.isLeaving)
W.panel.onLeave() RunTimers() assert(not W.panel.route)

-- the same without any guide shown before, as after deleting one: it can be saved and started
W.ref = nil W:ShowCategory("ideal") W:RefreshControls() W.startButton:Click() RunTimers()
assert(W.panel.route and not W.ref and W.startButton:IsShown() and W.startButton.style == "primary" and W.backButton:IsShown() and W.series:IsShown(), "no way to save")
do
    local id = W.panel.route.id
    W.startButton:Click() RunTimers()
    assert(R.list[id] and A.Progress() == id and not W.panel.route and W.ref and W.ref.group == A.RefOf(R.list[id], 1).group)
    -- deleted, then made again right away
    W:DeleteRows(R.list[id])[3].onClick() RunTimers() assert(not R.list[id] and not W.ref)
    W:ShowCategory("ideal") W.startButton:Click() RunTimers() assert(W.panel.route and W.startButton:IsShown())
end
