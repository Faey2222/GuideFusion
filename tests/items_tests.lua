-- Quest items in the bags: nothing that may still be needed is ever offered for deletion.
local QI, Q, W = GF.QuestItems, GF.QuestData, GF.MainWindow
local done, log, bags, cursor, deleted = {}, {}, { [0] = {}, [1] = {} }, nil, {}
C_QuestLog = {}
C_QuestLog.IsQuestFlaggedCompleted = function(id) return done[id] == true end
C_QuestLog.IsOnQuest = function(id) return log[id] == true end
C_Container = {
    GetContainerNumSlots = function(bag) return bags[bag] and 16 or 0 end,
    GetContainerItemInfo = function(bag, slot) local i = bags[bag][slot] return i and { itemID = i.id, stackCount = i.count, iconFileID = 134400, itemName = i.name, isLocked = i.isLocked } end,
    GetContainerItemQuestInfo = function(bag, slot) return { isQuestItem = false } end,
    PickupContainerItem = function(bag, slot) cursor = { bag, slot } end,
}
local CLASS = {}
C_Item = { GetItemInfoInstant = function(id) return id, "", "", CLASS.slot or "", 1, CLASS[id] or 12 end, GetItemSpell = function() return nil end, GetItemInfo = function() return "loaded" end }
function CursorHasItem() return cursor ~= nil end
function GetCursorInfo() if cursor then return "item", bags[cursor[1]][cursor[2]].id end end
function ClearCursor() cursor = nil end
function DeleteCursorItem() deleted[#deleted + 1] = bags[cursor[1]][cursor[2]].id bags[cursor[1]][cursor[2]] = nil cursor = nil end

local item = { id = 1, name = "x", places = {}, count = 1, isEquipment = false }
local function judge(id, change) local copy = {} for k, v in pairs(item) do copy[k] = v end copy.id = id for k, v in pairs(change or {}) do copy[k] = v end return QI.Judge(copy, QI.State()) end
assert(judge(2).verdict == "unclear", "judges without data")
local clock, calls = PY_CLOCK(), 0
local function called() calls = calls + 1 end
QI.Prepare(called) QI.Prepare(called) RunTimers() assert(QI.IsReady() and calls == 2)
print(("  item index %.2f s"):format((PY_CLOCK() - clock) / 1000))

-- every item objective of every quest the character can do
local counts, example, chain = {}, nil, nil
for _, id in ipairs(Q.AllIds()) do
    for _, objective in pairs((Q.Get("Quest", id, "objectives") or {})[3] or {}) do
        local thing = objective[1]
        if Q.IsForPlayer(id) and (Q.Get("Quest", id, "specialFlags") or 0) % 2 == 0 then
            done, log = {}, {}
            assert(judge(thing).verdict ~= "useless", "useless with nothing done: " .. thing)
            log[id] = true assert(judge(thing).reason == "ITEM_LOG") log = {}
            done[id] = true local report = judge(thing)
            counts[report.reason] = (counts[report.reason] or 0) + 1
            if report.verdict == "useless" then
                assert(#report.quests > 0) for _, q in ipairs(report.quests) do assert(done[q]) end
                example = example or thing
                assert(judge(thing, { isEquipment = true }).verdict == "unclear")
            elseif report.reason == "ITEM_CHAIN" then chain = chain or { thing, report.quests[1], id } end
        end
    end
end
for reason, n in pairs(counts) do print("  after the quest", reason, n) end
assert(example and chain and counts.ITEM_DONE > 200)
-- a quest 0 never follows, and what players reported is judged as it should be
do
    local always = { isUsable = true }
    for thing, quest in pairs({ [3248] = 252, [268520] = 95124, [10515] = 3463, [11569] = 4292, [11570] = 4292, [274981] = 95066, [12815] = UnitFactionGroup("player") == "Horde" and 5098 or 5097 }) do
        done, log = { [quest] = true }, {} local r = judge(thing, always)
        assert(r.verdict == "useless" and r.quests[1] == quest, thing .. " " .. r.reason)
        assert((r.note ~= nil) == (thing == 10515) and (not r.note or GF.L[r.note]))
        done = {} assert(judge(thing, always).verdict ~= "useless", thing) log[quest] = true assert(judge(thing, always).reason == "ITEM_LOG")
    end
    done, log = { [3463] = true }, {} assert(judge(10515, { isEquipment = true }).verdict == "useless")
    done = {} for _, id in ipairs(Q.AllIds()) do done[id] = true assert(id ~= 0) end
    for _, id in ipairs(Q.Reader("Item").GetAllIds()) do for _, q in ipairs(judge(id, always).quests) do assert(q ~= 0, "quest 0") end end
    for _, thing in ipairs({ 21986, 22049, 22057, 21571, 12928 }) do assert(judge(thing, always).verdict == "unclear", thing) end
    assert(judge(example).verdict == "useless" and judge(example, { isGoods = true }).reason == "ITEM_USEFUL")
    -- handed in again and again: listed only while the quest is in the log. A material never is
    bags[0][1], bags[0][2] = { id = 12840, count = 9, name = "Scourgestone" }, { id = 11754, count = 1, name = "Black Diamond" }
    assert(#QI.InBags() == 1 and #QI.Report() == 0) log = { [5510] = true } assert(#QI.Report() == 1 and QI.Report()[1].verdict == "needed")
    local info = C_Item.GetItemInfo log = {} bags[0][2] = { id = example, count = 1, name = "Goods" }
    local quality, bind, isReagent = 2, 0, false
    C_Item.GetItemInfo = function() return "x", "", quality, 1, 1, "", "", 1, "", 1, 1, 12, 0, bind, 0, nil, isReagent end
    local function goods() for _, thing in ipairs(QI.InBags()) do if thing.id == example then return thing.isGoods end end end
    assert(goods() == true) bind = 4 assert(goods() == false) bind, quality = 0, 1 assert(goods() == false)
    isReagent = true assert(goods() == nil) bind = 4 assert(goods() == false) C_Item.GetItemInfo = info
    bags[0] = {}
end
-- the chain is finished as well: now it may go, unless something else follows
done = { [chain[3]] = true } assert(judge(chain[1], { isUsable = true }).verdict == "unclear")
done, log = { [chain[3]] = true, [chain[2]] = true }, {} assert(judge(chain[1]).quests[1] ~= chain[2])
assert(judge(99999999).reason == "ITEM_UNKNOWN")
-- what the guide says to destroy may go, but never what a quest in the log or an open one asks for
do
    local thing, quest, after, always = chain[1], chain[3], chain[2], { isUsable = true }
    local routes, guide, progress = GuideFusionRoutes, RXPNS.currentGuide, RXPNS.GetGuideProgress
    GuideFusionRoutes = {} done, log = { [quest] = true }, {} assert(judge(thing, always).reason == "ITEM_CHAIN")
    RXPNS.currentGuide = { name = "a", group = "b", steps = { { elements = {} }, { elements = { { tag = "destroy", id = thing } } } } }
    RXPNS.GetGuideProgress = function() return 1 end QI.Learn() assert(judge(thing, always).verdict == "unclear", "before the guide says so")
    RXPNS.GetGuideProgress = function() return 2 end QI.Learn() assert(judge(thing, always).reason == "ITEM_GUIDE" and judge(thing, always).verdict == "useless")
    RXPNS.currentGuide = { name = "c", group = "b", steps = { { elements = {} } } } QI.Learn() assert(judge(thing, always).verdict == "useless", "forgotten in the next guide")
    log[quest] = true assert(judge(thing, always).verdict == "needed") done, log = {}, {} assert(judge(thing, always).verdict ~= "useless")
    GuideFusionRoutes, RXPNS.currentGuide, RXPNS.GetGuideProgress = routes, guide, progress
end

-- the page
done, log = {}, {}
for _, id in ipairs(Q.AllIds()) do done[id] = true end
bags[0][1], bags[0][3] = { id = example, count = 3, name = "Left over" }, { id = 99999999, count = 1, name = "Odd thing" }
bags[1][2], bags[1][3] = { id = example, count = 2, name = "Left over" }, { id = 2589, count = 20, name = "Linen Cloth" } CLASS[2589] = 7
GuideFusion_Toggle() RunTimers() W.modeTabs.buttons.items:Click() RunTimers()
assert(W.mode == "items" and W.area == "library" and #W.list.rows == 1 and W.list.rows[1].tail == "5" and #W.itemReports == 2)
assert(W.startButton:IsShown() and W.startButton.label:GetText() == GF.L.ITEM_DELETE and not W.routeButton:IsShown() and not W.adaptButton:IsShown() and not W.levelFilter.frame:IsShown())
assert(W.detail.empty:GetText():find("Left over"))
assert(not W.search:IsShown(), "a search for guides among the items")
W:ShowDungeons() RunTimers() assert(W.search:IsShown()) W:ShowItems() RunTimers() assert(not W.search:IsShown())
-- a click only asks, the second one deletes a single stack
local asked W.menu.Show = function(_, rows) asked = rows end
W.startButton:Click() assert(asked and #deleted == 0 and asked[1].text:find("3x Left over"))
asked[2].onClick() RunTimers() assert(#deleted == 1 and deleted[1] == example and W.list.rows[1].tail == "2")
-- needed again in the meantime, in combat, something at the cursor: nothing happens
W.startButton:Click() local quest = W:PickedItem().quests[1] log[quest] = true asked[2].onClick() RunTimers() assert(#deleted == 1 and W.list.rows[1].isHint and not W.startButton:IsShown())
log = {} W:ShowItems() local fight = InCombatLockdown InCombatLockdown = function() return true end assert(not QI.Delete(example)) InCombatLockdown = fight
cursor = { 0, 3 } assert(not QI.Delete(example) and cursor) cursor = nil
bags[1][2].isLocked = true assert(not QI.Delete(example) and not cursor) bags[1][2].isLocked = nil
assert(not QI.Delete(99999999) and #deleted == 1)
W.side.rows[3].onClick() assert(#W.list.rows == 1 and W.list.rows[1].text == "Odd thing" and not W.startButton:IsShown())
W.modeTabs.buttons.guides:Click() RunTimers() assert(W.mode == "guides" and not W:PickedItem() and W.search:IsShown())

-- the popup: speaks up once with a sound, deletes one stack or keeps for good
do
    local P, S = GF.ItemPopup, GF.Settings
    local now, clock = 1000, GetTime GetTime = function() return now end
    local function sounds() local n = 0 for _, s in ipairs(SOUNDS_PLAYED) do if s == "leftover" then n = n + 1 end end return n end
    local function shown() return P.frame ~= nil and P.frame:IsShown() end
    -- a second item that is left over as well
    local other
    done, log = {}, {} for _, id in ipairs(Q.AllIds()) do done[id] = true end
    for _, id in ipairs(Q.AllIds()) do
        for _, o in pairs((Q.Get("Quest", id, "objectives") or {})[3] or {}) do
            if not other and o[1] ~= example and judge(o[1]).verdict == "useless" then other = o[1] end
        end
    end
    bags[0] = { [1] = { id = example, count = 3, name = "A left over" }, [2] = { id = 99999999, count = 1, name = "Odd thing" } }
    bags[1] = { [1] = { id = example, count = 2, name = "A left over" }, [4] = { id = other, count = 1, name = "B left over" } }
    deleted, cursor = {}, nil
    local before = sounds()
    local fight = InCombatLockdown InCombatLockdown = function() return true end P.Check() assert(not shown()) InCombatLockdown = fight
    S.Set("itemPopup", false) RunTimers() P.Check() assert(not shown() and sounds() == before) S.Set("itemPopup", true) RunTimers()
    P.Check() assert(shown() and sounds() == before + 1 and P.frame.name:GetText() == "3x A left over" and P.frame.more:GetText():find("1"))
    P.Check() assert(sounds() == before + 1, "sounds twice")
    P.frame.delete:Click() P.frame.keep:Click() assert(#deleted == 0 and P.report.item.id == example, "a click too early counts")
    local gone, take = bags[0][1], DeleteCursorItem DeleteCursorItem = function() take() bags[0][1] = gone end -- the client is slow
    now = now + 1 P.frame.delete:Click() P.frame.delete:Click()
    assert(#deleted == 1 and shown() and P.frame.name:GetText() == "2x A left over", "waits for the client")
    bags[0][1], DeleteCursorItem = nil, take RunTimers()
    assert(#deleted == 1 and deleted[1] == example and P.frame.name:GetText() == "2x A left over", "one stack per click")
    now = now + 2 P.frame.keep:Click()
    assert(#deleted == 1 and GuideFusionRoutes.keptItems[example] and P.report.item.id == other and sounds() == before + 1)
    -- needed again since the popup came up: stays, says so
    now = now + 1 local quest = P.report.quests[1] log[quest] = true P.frame.delete:Click()
    assert(#deleted == 1 and P.frame.reason:GetText() == GF.L.ITEM_DELETE_FAILED) RunTimers() assert(not shown()) log = {}
    P.Check() assert(shown() and P.report.item.id == other and sounds() == before + 1)
    P.Hide() now = now + 1 P.Check() now = now + 1 P.frame.delete:Click() assert(not shown(), "stays open after the last one") RunTimers()
    assert(#deleted == 2 and deleted[2] == other and not shown(), "kept item is asked about again")
    -- closed without an answer: quiet for all waiting items, then back with the sound
    GuideFusionRoutes.keptItems = {} now = now + 4
    bags[0][1], bags[1][4] = { id = example, count = 3, name = "A left over" }, { id = other, count = 1, name = "B left over" }
    P.Check() assert(shown() and P.frame.more:GetText():find("1")) local heard = sounds()
    P.frame.close:Click() assert(not shown() and #deleted == 2 and not next(GuideFusionRoutes.keptItems))
    now = now + 299 RunTimers() P.Check() assert(not shown(), "back too early")
    now = now + 301 P.Check() assert(shown() and sounds() == heard + 1, "not back after ten minutes")
    -- the message without its sound
    S.Set("soundItems", false) RunTimers() P.frame.close:Click() now = now + 600 P.Check() assert(shown() and sounds() == heard + 1, "sounds although turned off")
    S.Set("soundItems", true) RunTimers()
    -- removed by the player in the meantime: stays away, the other one still asks
    P.frame.close:Click() bags[0][1], bags[1][1] = nil, nil now = now + 600 P.Check()
    assert(shown() and P.report.item.id == other and P.frame.more:GetText() == "")
    P.frame.close:Click() bags[1][4] = nil now = now + 600 P.Check() assert(not shown())
    -- stays where the player put it, for other items and after a reload
    bags[0][1] = { id = example, count = 1, name = "A left over" } P.Check() assert(shown())
    local stop = P.frame.StopMovingOrSizing P.frame.StartMoving = function() end
    P.frame.StopMovingOrSizing = function(f) f:ClearAllPoints() f:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", 333, 444) end
    local function isThere() local point, _, relative, x, y = P.frame:GetPoint() return point == "TOPLEFT" and relative == "BOTTOMLEFT" and x == 333 and y == 444 end
    P.frame.scripts.OnDragStart(P.frame) P.frame.scripts.OnDragStop(P.frame) assert(isThere())
    P.Hide() bags[0][1], bags[1][4] = nil, { id = other, count = 1, name = "B left over" } P.Check() assert(P.report.item.id == other and isThere())
    P.Hide() P.frame = nil P.Check() assert(shown() and isThere(), "place lost after a reload")
    P.Hide() GuideFusionDB.floating.itemPopup = nil bags[1][4] = nil
    -- not loaded by the client yet: never offered if a chain may go on
    local info = C_Item.GetItemInfo C_Item.GetItemInfo = function() return nil end
    for _, thing in ipairs(QI.InBags()) do assert(thing.isUsable) end C_Item.GetItemInfo = info
    GetTime = clock
end

-- Names in the language of the game: guides are English, the game may not be.
do
    local real, N, DB = GetLocale, GF.Names, GetLibQuestieDB(1, "GuideFusion")
    assert(N.Local("Haldarr Trickster") == nil and N.Translate("|cFFFF0000Mountain Boar|r") == "|cFFFF0000Mountain Boar|r", "changes an English game")
    GetLocale = function() return "deDE" end DB.l10n.SetLocale("deDE")
    local text = "Kill |cFFFF0000Mountain Boars|r near |cFF00FF00Nobody Knows This|r"
    N.Translate(text) N.Local("Haldarr Trickster") local start = PY_CLOCK() RunTimers() local took = PY_CLOCK() - start
    N.Local("Haldarr Trickster") N.Translate(text) RunTimers()
    local one, boar = N.Local("Haldarr Trickster"), N.Local("Mountain Boar")
    print(("  names found in %.2f s: %s, %s | %s"):format(took / 1000, tostring(one), tostring(boar), N.Translate(text)))
    assert(one and boar and N.Translate(text):find(boar, 1, true) and N.Translate(text):find("|cFF00FF00Nobody Knows This|r", 1, true))
    local goal = GF.Arrow.GoalText({ kind = "complete", text = text }) assert(goal:find(boar, 1, true) and not goal:find("Mountain Boar", 1, true), "English at the arrow")
    -- translated by a machine: what is left in English tells whom of the step it means (Jabbering Ghoul, seen in the game)
    local source = GF.Sources.Get("restedxp") local at, step, guide = 1, { index = 1, elements = {} }, RXPNS.currentGuide RXPNS.currentGuide = { name = "x", steps = { step } }
    local kept, ghoul, charm = step.elements, N.Local("Jabbering Ghoul"), DB.Item.Get(12722, "name")
    assert(ghoul and charm and charm ~= "Good Luck Other-Half-Charm")
    local function line(words, ...)
        step.elements = { { tag = "text", text = words, textOnly = true, step = step }, ... }
        for i = 2, #step.elements do step.elements[i].step = step end
        return source.GetStepLines(at)[1].text
    end
    local unit = { tag = "unitscan", textOnly = true, unitlist = { "Jabbering Ghoul" } }
    local said = line("Kill the |cRXP_ENEMY_Jabbering Ghul|r for |T133444:0|t[Gut Luck Anderes-Half-Bezauberung]", unit, { tag = "collect", id = 12722, text = "x" })
    print("  half translated: " .. said)
    assert(said:find(ghoul, 1, true) and said:find("[" .. charm .. "]", 1, true) and not said:find("Jabbering") and not said:find("Luck"), said)
    local arrow = GF.Arrow.GoalText({ kind = "complete", text = "|cFFFF5722Jabbering Ghul|r" }) assert(arrow:find(ghoul, 1, true), "the arrow says something else")
    said = line("Kill |cRXP_ENEMY_Gut Luck Half|r", { tag = "complete", questId = 5051, text = "x 0/1" }) assert(said:find(charm, 1, true), said)
    assert(line("Kill |cRXP_ENEMY_Jabbering Nobody|r"):find("Jabbering Nobody"), "nobody of the step is meant")
    assert(line("Kill |cRXP_ENEMY_Irgendein Ghul|r", unit):find("Irgendein Ghul"), "a name of its own")
    local two = { tag = "mob", textOnly = true, unitlist = { "Mountain Boar", "Mountain Cougar" } }
    assert(line("Kill |cRXP_ENEMY_Mountain Biest|r", two):find("Mountain Biest"), "could be either")
    assert(line("Kill |cRXP_ENEMY_Mountain Eber|r", { tag = "mob", textOnly = true, unitlist = { "3::3", "Mountain Boar" } }):find(boar, 1, true))
    assert(line("Get |T1:0|t[Ice Cold Milk]"):find("[" .. N.Local("Ice Cold Milk") .. "]", 1, true), "items in brackets")
    step.elements, RXPNS.currentGuide = kept, guide
    GetLocale = real DB.l10n.SetLocale("enUS")
    for _, o in ipairs(GF.QuestData.Objectives(4101)) do assert(#GF.QuestData.Spots(o) == 31 and #GF.QuestData.ItemSpots(o.item) == 31, "where the Warpwoods are") end
end

-- a quest the character could have and does not (Threat of the Winterfall, seen in the game)
do
    local level, class, race, side = UnitLevel, UnitClass, UnitRace, UnitFactionGroup
    UnitLevel = function() return 56 end UnitFactionGroup = function() return "Alliance" end
    done, log = {}, {} assert(Q.IsMissing(5082), "says nothing")
    log[5082] = true assert(not Q.IsMissing(5082)) log[5082] = nil done[5082] = true assert(not Q.IsMissing(5082)) done[5082] = nil
    assert(not Q.IsMissing(5084), "another quest comes first") done[5083] = true assert(Q.IsMissing(5084)) done[5083] = nil
    UnitLevel = function() return 51 end assert(not Q.IsMissing(5082), "too early") UnitLevel = function() return 56 end
    local SW, ref, real, clock = GF.StepWindow, GF.Sources.GetActive, GF.Sources.Get, GetTime local now = 1000 GetTime = function() return now end
    if not SW.frame then SW.Create() end GF.Settings.Set("trackerView", "compact")
    local lines = { { text = "0/8", questId = 5082, isDone = false } }
    GF.Sources.GetActive = function() return { sourceId = "test", id = "x", name = "x", revision = 1 }, 1 end
    GF.Sources.Get = function() return { GetTimers = function() return {} end, GetState = function() return { name = "x", step = 1, total = 2, following = {}, steps = { { index = 1, isMain = true, lines = lines } } } end } end
    SW.Read() assert(not (SW.wait and SW.wait:IsShown()), "a flash after the login") now = now + 4 SW.Read()
    assert(SW.wait:IsShown() and SW.wait.about.text:find("Threat of the Winterfall", 1, true) and SW.wait.about.hint:find("Donova Snowden", 1, true))
    SW.wait.scripts.OnClick(SW.wait, "LeftButton") local target = GF.Trip.target assert(target and target.map == 1452 and math.abs(target.x - 0.3127) < 0.001)
    SW.wait.scripts.OnClick(SW.wait, "LeftButton") assert(GF.Trip.target == nil and SW.wait:IsShown())
    log[5082] = true SW.Read() assert(not SW.wait:IsShown(), "stays although the quest was accepted") log[5082] = nil
    lines[1].isInfo = true SW.Read() now = now + 9 SW.Read() assert(not SW.wait:IsShown(), "asks for a quest the step does not need") lines[1].isInfo = nil
    lines[2] = { text = "accept", sign = { kind = "accept" }, isDone = false } SW.Read() now = now + 9 SW.Read() assert(not SW.wait:IsShown(), "the step says so itself")
    GF.Sources.GetActive, GF.Sources.Get, GetTime, UnitLevel, UnitFactionGroup = ref, real, clock, level, side
end

-- The arrow is about the same step as the step window, in every step of whole guides: one with the hearthstone or without
-- a place of its own used to show the text of the next one.
do
    local T, source, find, clock, load, progress = GF.Trip, GF.Sources.Get("restedxp"), GF.Router.Find, GetTime, RXPNS.LoadGuide, RXPNS.GetGuideProgress
    local guide, frame, way, now, at = RXPNS.currentGuide, RXPNS.RXPFrame, RXPNS.activeWaypoints, 1e5, 1
    GF.Router.Find = function(_, _, done) done(nil) return function() end end GetTime = function() return now end
    RXPNS.LoadGuide = function(_, each) RXPNS.currentGuide = RXPNS.ProcessGuideTable(RXPNS:FetchGuide(each)) RXPCData.guideProgress = {} MESSAGES.RXP_GUIDE_LOADED() end
    RXPNS.GetGuideProgress = function() return at end
    if not MESSAGES.RXP_GUIDE_LOADED then
        for _, f in ipairs(ALL_FRAMES) do if f.scripts.OnEvent then pcall(f.scripts.OnEvent, f, "ADDON_LOADED", "GuideFusion") end end
    end
    local seen, later = 0, 0
    for g, ref in ipairs(source.GetGuides()) do
        if g > 6 then break end
        at = 1 source.Activate(ref) RunTimers() RunTimers()
        for i, step in ipairs(RXPNS.currentGuide and RXPNS.currentGuide.steps or {}) do
            if not step.completewith and not step.hidewindow then
                at, now, step.active, step.index, RXPNS.activeWaypoints = i, now + 5, true, i, {}
                RXPNS.RXPFrame = { activeSteps = { step } }
                T.Refresh() RunTimers() RunTimers()
                local purpose, goal, shown = T.Purpose(), T.Goal(), {}
                for _, line in ipairs(source.GetState(0).steps[1].lines) do shown[#shown + 1] = GF.Theme.WithoutColors(line.text) end
                if purpose and goal then
                    local said = GF.Theme.WithoutColors(GF.Arrow.GoalText(purpose))
                    seen, later = seen + 1, later + (goal.step ~= i and 1 or 0)
                    assert(purpose.step == i and table.concat(shown, "\n"):gsub("|T.-|t", ""):find(said, 1, true), "step " .. i .. ": the arrow says " .. said .. ", the window " .. table.concat(shown, " / "))
                end
                step.active = nil
            end
        end
    end
    print(("  arrow and step window agree in %d steps, %d of them without a place"):format(seen, later)) assert(seen > 100 and later > 0)
    GF.Router.Find, GetTime, RXPNS.LoadGuide, RXPNS.GetGuideProgress = find, clock, load, progress
    RXPNS.currentGuide, RXPNS.RXPFrame, RXPNS.activeWaypoints = guide, frame, way
end

-- The end of a guide with RestedXP's own code: a task alongside or a missing guide kept it at the last step without a word.
do
    local source, refs = GF.Sources.Get("restedxp"), GF.Sources.Get("restedxp").GetGuides()
    local free = setmetatable({}, { __index = function() return function() end end })
    local saved, said, window = {}, nil, RXPNS.RXPFrame
    for key, value in pairs({ inventoryManager = free, targeting = free, comms = free, UpdateMap = free.x, ScheduleTask = free.x, SendEvent = free.x,
        QueueMessage = free.x, UpdateItemFrame = free.x, v2 = { IsEnabled = function() return true end, events = { Trigger = function(_, event, steps) if event == "UpdateActiveSteps" then RXPNS.RXPFrame = { activeSteps = steps } end end }, state = { player = {} }, ClearActiveStepEventWatchers = free.x } }) do
        saved[key], RXPNS[key] = RXPNS[key] or false, value
    end
    local setStep, load, guide, announce, lead = RXPNS.SetStep, RXPNS.LoadGuide, RXPNS.currentGuide, GF.Notice.Announce, GuideFusionRoutes and GuideFusionRoutes.lead
    GuideFusionRoutes = GuideFusionRoutes or {} GuideFusionRoutes.lead = "restedxp"
    hooksecurefunc = function(owner, key, after) local before = owner[key] owner[key] = function(...) local r = before(...) after(...) return r end end
    local stepped = MESSAGES.RXP_STEP_ACTIVATED source.OnStepChanged(function() end) MESSAGES.RXP_STEP_ACTIVATED = stepped hooksecurefunc = function() end
    local opened
    RXPNS.LoadGuide = function(_, each) opened = each.name RXPNS.currentGuide = { name = each.name, group = each.group, key = each.name, steps = { { elements = {}, index = 1, level = 0 } }, labels = {}, version = 1 } end
    GF.Notice.Announce = function(_, _, text, note, _, label) said = { text, note, label } end
    local function finish(isBlocked, next)
        local last = { elements = { { tag = "fly", text = "Fly to Winterspring" } }, index = 2, level = 0 }
        local side = { elements = { { tag = "destroy", id = 1, text = "Side" } }, index = 1, level = 0, sticky = isBlocked or nil }
        RXPNS.currentGuide = { name = "56-57 X", group = refs[1].group, key = "end" .. tostring(next) .. tostring(isBlocked), steps = { side, last }, labels = {}, next = next, version = 1 }
        RXPNS.guides[refs[1].group .. "||56-57 X"] = RXPNS.currentGuide
        RXPCData.stepSkip, RXPCData.guideProgress, RXPNS.lastStepUpdate, opened, said = {}, {}, 0, nil, nil
        RXPNS.SetStep(2) assert(not source.IsOver() and source.GetState(0).steps[1].lines[1].text:find("Winterspring"))
        last.elements[1].skip = true RXPNS.UpdateStepCompletion() assert(RXPNS.loadNextStep) RXPNS.loadNextStep = false
        RXPNS.SetStep(RXPNS.GetGuideProgress() + 1)
    end
    local real = refs[2].handle.name
    GuideFusionRoutes.discards = nil finish(true, real) GuideFusionRoutes.discards = nil MESSAGES.RXP_STEP_ACTIVATED()
    assert(GuideFusionRoutes.discards[1], "learns what may go only with the list open") RunTimers()
    finish(false, real) assert(opened == real) RunTimers() GF.Ending.Leave() assert(not said and not source.IsOver(), "spoke although RestedXP went on")
    finish(true, real) assert(opened == nil and source.IsOver(), "RestedXP went on by itself") RunTimers()
    assert(opened == real and said and said[2]:find(GF.Theme.RouteName(refs[2].name), 1, true) and not source.IsOver(), "stayed at the last step")
    MOCK_COMBAT = true finish(true, real) RunTimers() assert(opened == nil and not said) MOCK_COMBAT = nil GF.Ending.Leave() assert(opened == real, "not after the fight")
    finish(false, "Group\\57-58 Nowhere;58-59 Other") RunTimers()
    assert(opened == nil and said[2] == GF.L.GUIDE_DONE_MISSING:format("57-58 Nowhere") and said[3] == GF.L.MORE_RECOMMENDED, said and said[2] or "silent")
    said = nil GF.Ending.Leave() assert(not said, "said twice") assert(source.GetState(0).steps[1].lines[1].text == GF.L.GUIDE_OVER)
    GF.Trip.Refresh() RunTimers() assert(GF.Trip.Goal() == nil, "the arrow still leads to the finished step")
    source.GoToStep(-1) assert(not source.IsOver(), "over although the player went back")
    finish(false, nil) RunTimers() assert(said[2] == GF.L.GUIDE_OVER)
    -- started by the player at its last step it begins anew; in the middle, or as an open tab, it goes on
    local target, total = refs[2], source.ReadChapter(refs[2]).steps assert(total > 3)
    local function startAt(step, isResumed)
        RXPNS.SaveGuideProgress(RXPNS.guides[target.handle.group .. "||" .. target.handle.name], step)
        assert(GF.Sources.Activate(target, isResumed)) return (RXPNS.GetGuideProgress(RXPNS.guides[target.handle.group .. "||" .. target.handle.name]))
    end
    RXPNS.LoadGuide = function() end
    local P, step = GF.Progress, startAt(3) GuideFusionRoutes.ended = nil
    target.revision = "anew" -- the one before is known as done by its quests
    P.Remember(target, { -1, -2 }, total) RXPNS.currentGuide = nil
    local facts = GF.RouteAdapter.Facts GF.RouteAdapter.Facts = function() return { IsDone = function() return false end } end
    assert(not P.IsCompleted(target) and not source.HasEnded(target, nil), "ticked off in the middle") startAt(total, true)
    assert(P.IsCompleted(target) and W:GuideRow(target, "guides").tailIcon == "done", "no tick at the last step") GuideFusionRoutes.ended, GF.RouteAdapter.Facts = nil, facts
    assert(startAt(total) == 1, "over as soon as it opens") assert(startAt(3) == 3, "lost its place") assert(startAt(total, true) == total, "a tab lost its place")
    startAt(total) assert(step == 3 and P.HasEnded(target) and not source.HasEnded(target, total), "the tick is gone once it begins anew") GuideFusionRoutes.ended = nil
    for key, value in pairs(saved) do RXPNS[key] = value or nil end RXPNS.RXPFrame, RXPNS.guides[refs[1].group .. "||56-57 X"] = window, nil
    RXPNS.SetStep, RXPNS.LoadGuide, RXPNS.currentGuide, GF.Notice.Announce, GuideFusionRoutes.lead = setStep, load, guide, announce, lead
    print("  end of a guide: next one, task alongside, fight, missing guide")
end

-- while the list looks for what is done it says so, and stops once the ticks are there
do
    local P, timer, later = GF.Progress, C_Timer.After, {}
    W.category, W.query = "all", "" W.modeTabs.buttons.guides:Click() RunTimers()
    W.isCounting = false for _, ref in ipairs(GF.Sources.GetGuides()) do P.Remember({ sourceId = ref.sourceId, id = ref.id, revision = "old" }) end
    local levelOf = UnitLevel UnitLevel = function() return 60 end -- old enough for every guide
    GuideFusionRoutes.counted = nil C_Timer.After = function(_, go) later[#later + 1] = go end
    W:ShowGuides() local counter = W.counter assert(W.isCounting and counter:IsShown() and P.Share() and not W.pageNote:IsShown(), "nothing says that it is loading")
    counter.scripts.OnUpdate(counter, 0.3) local said = counter.text:GetText() assert(said:find("%d"), said)
    W:ShowNews() assert(not counter:IsShown(), "on another page") W.modeTabs.buttons.guides:Click() assert(counter:IsShown())
    local at = 1 while later[at] do later[at]() at = at + 1 end
    assert(not W.isCounting and not counter:IsShown() and P.Share() == nil, "goes on although all is known")
    assert(W.pageNote:IsShown(), "the number of guides is gone")
    -- after a reload the numbers of last time are there, and only what is not finished is read again, without a word
    local refs, facts, has = P.Uncounted(GF.Sources.GetGuides()), GF.RouteAdapter.Facts, {} assert(#refs == 0)
    for _, ref in ipairs(GF.Sources.GetGuides()) do local done, total = P.Of(ref) if done and total > 0 then refs[#refs + 1], has[ref] = ref, done end end
    local target = assert(refs[1]) local key = target.sourceId .. ":" .. target.id local stored = assert(GuideFusionRoutes.counted[key])
    for _, value in pairs(stored) do assert(type(value) ~= "table", "stores the quests of a guide") end
    local function reload() for _, ref in ipairs(refs) do P.Remember({ sourceId = ref.sourceId, id = ref.id, revision = "old" }) end W.isCounting, later = false, {} end
    reload() stored.done, stored.total = 1, 4 assert(#P.Pending({ target }) == 1 and not P.HasUnknown({ target }))
    local done, total = P.Of(target) assert(done == 1 and total == 4, "forgot the numbers")
    W:ShowGuides() assert(W.isCounting and not counter:IsShown() and W.pageNote:IsShown(), "says that it checks although all is known")
    at = 1 while later[at] do later[at]() at = at + 1 end assert(P.Of(target) == has[target] and stored ~= GuideFusionRoutes.counted[key], "the old numbers stay")
    reload() stored = GuideFusionRoutes.counted[key] stored.done, stored.total = 4, 4 assert(#P.Pending({ target }) == 0, "reads a finished guide again")
    stored.revision = "changed" assert(#P.Pending({ target }) == 1 and P.HasUnknown({ target }) and P.Of(target) == nil, "numbers of an older guide")
    C_Timer.After, UnitLevel = timer, levelOf
end
