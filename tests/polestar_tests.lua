-- Polestar's real core and guides: reading, following, and who leads if RestedXP is there too.
local P, Src, SW, S, T = GF.Polestar, GF.Sources, GF.StepWindow, GF.Settings, GF.Trip
local E = Polestar.Engine
GuideFusionDB, GuideFusionRoutes = {}, {}
local hasRXP = rawget(_G, "RXP") ~= nil
assert(P.IsAvailable() and not P.IsMismatched())
for _, f in ipairs(ALL_FRAMES) do
    if f.scripts.OnEvent then pcall(f.scripts.OnEvent, f, "ADDON_LOADED", "GuideFusion") end
end
GF.Routes.OnEvent("PLAYER_LOGIN")
local player = { wx = 0, wy = 0, instance = 1 }
local library = GF.World.Library()
function library.GetPlayerWorldPosition() return player.wx, player.wy, player.instance end
SW.Create() GF.Arrow.Create() GF.ActionBar.Create() RunTimers()

-- all guides of the character
local refs, groups, nodes, leveling = P.GetGuides(), {}, 0, {}
assert(#refs > 80 and P.GetGuides() == refs)
for _, ref in ipairs(refs) do
    assert(not groups[ref.id]) groups[ref.id] = true
    local low, high = ref.name:match("^(%d+)%-(%d+) %S")
    assert(ref.isSide or tonumber(low) <= tonumber(high), ref.name)
    assert(not ref.name:find("[{}|]") and ref.group:find("^Polestar: %u"))
    if not ref.isSide then leveling[#leveling + 1] = ref end
    local chapter, err = P.ReadChapter(ref)
    assert(chapter, err)
    assert(chapter.steps > 0 and chapter.quests == #chapter.questIds)
    local step = 0
    for _, node in ipairs(chapter.nodes) do
        assert(node.x >= 0 and node.x <= 1 and node.y >= 0 and node.y <= 1 and node.wx and node.instance, ref.id)
        assert(node.step >= step and node.step <= chapter.steps + 1, ref.id .. " " .. node.step)
        assert(not (node.text or ""):find("[{}]"), node.text)
        -- both ways to the place have to end at the same one
        local wx, wy = GF.Geo.ToWorld(node.map, node.x, node.y)
        assert(math.abs(wx - node.wx) < 1 and math.abs(wy - node.wy) < 1, ref.id .. ":" .. node.step)
        step, nodes = node.step, nodes + 1
    end
    -- Polestar forgets the steps again, as after its own looks
    local guide = Polestar.Guides.Get(ref.id)
    assert(rawget(guide, "stepsSrc") == nil or rawget(guide, "steps") == nil or E.TabIds()[ref.id], ref.id)
end
assert(#leveling > 20 and nodes > 4000)
print("   " .. #refs .. " guides, " .. nodes .. " places")

-- the lists of the window know them, and those for leveling can be adapted
assert(GF.DungeonIndex.Groups(refs)[1].name == "Polestar: " .. GF.L.POLESTAR_Leveling)
assert(not GF.Routes.IsForeign(refs[1]) and GF.Routes.OriginName(refs[1]) == nil, "another look than RestedXP")
for _, ref in ipairs(refs) do assert(Src.CanAdapt(ref) == not ref.isSide) end
do -- all of them that lead through levels are a base for dynamic guides
    local count = 0
    for _, ref in ipairs(Src.GetBases()) do assert(not ref.isSide) count = count + (ref.sourceId == "polestar" and 1 or 0) end
    assert(count == #leveling and table.concat(Src.BaseTitles(), "+") == (hasRXP and "RestedXP+Polestar" or "Polestar"))
end
for _, advice in ipairs(GF.Advisor.Recommend(refs, PLAYER.level)) do assert(not advice.ref.isSide) end
assert(#GF.Advisor.Recommend(refs, PLAYER.level) > 0)
do
    local W = GF.MainWindow
    W:Toggle() W.category = "all" W:ShowGuides() RunTimers()
    -- below the title of their addon, which can be closed and then counts for all of them
    do
        local titles, groups = {}, {}
        local function read() titles, groups = {}, {} for _, r in ipairs(W.list.rows) do if r.isSource then titles[#titles + 1] = r elseif r.isGroup then groups[#groups + 1] = r end end end
        local isAlone = #Src.Get("restedxp").GetGuides() == 0
        for _, key in ipairs({ "all", "yes", "no" }) do
            W:ShowCategory(key) read() local n = 0 for _, r in ipairs(titles) do n = n + tonumber(r.tail) end
            local inGroups = 0 for _, r in ipairs(groups) do inGroups = inGroups + tonumber(r.tail) assert((r.indent ~= nil) == not isAlone) end
            assert(isAlone and #titles == 0 or not isAlone and n == inGroups, key)
        end
        W:ShowCategory("all") read()
        if not isAlone then
            local last = titles[#titles] assert(#titles == 2 and titles[1].text == "RestedXP" and last.text == "Polestar" and last.isOpen and W.list.rows[1] == titles[1])
            for _, r in ipairs(groups) do assert(not (r.label or r.text):find("^Polestar: ")) end
            local before, tail = #groups, last.tail last.onClick() read()
            assert(#groups < before and #titles == 2 and not titles[2].isOpen and titles[2].tail == tail)
            titles[2].onClick() read() assert(#groups == before and titles[2].isOpen)
        end
    end
    W:Open(leveling[2]) RunTimers()
    assert(W.journey and #W.journey.nodes > 20 and W.adaptButton:IsShown())
    -- planning ways is spread over many frames in the game, here they would all come at once
    local find = GF.Router.Find GF.Router.Find = function() return function() end end
    W:AdaptGuide() RunTimers() assert(W.panel.route and #W.panel.route.entries > 20 and not W.isCreating)
    for _, tab in ipairs({ "omitted", "change" }) do W.panel.tab = tab W.panel.onRefresh() RunTimers() assert(#W.list.rows > 3) end
    W.panel.onLeave() RunTimers() assert(not W.panel.route) GF.Router.Find = find
    assert(GF.Ideal.Dungeons(PLAYER.level, PLAYER.level + 5))
    W:Toggle()
end

-- following
local guide
for _, ref in ipairs(leveling) do
    local low, high = ref.name:match("^(%d+)%-(%d+)")
    if tonumber(low) <= PLAYER.level and PLAYER.level < tonumber(high) then guide = guide or ref end
end
assert(guide and Src.Activate(guide)) RunTimers()
assert(E.GetGuide().id == guide.id and Src.GetActive().id == guide.id and GuideFusionRoutes.lead == "polestar")
local _, step = Src.GetActive()
local state = P.GetState(2)
assert(state.step == step and state.total == #P.GetStepList() and #state.steps >= 1 and #state.following == 2 and not state.problem)
local task
for _, line in ipairs(state.steps[1].lines) do
    assert(line.text ~= "" and not line.text:find("|c"))
    task = task or line.Toggle and not line.isDone and line or nil
end
assert(task)

-- a tick reaches Polestar and can be taken back
task.Toggle(true) RunTimers()
local function find(text)
    for _, line in ipairs(P.GetState(0).steps[1].lines) do if line.text == text then return line end end
end
if select(2, Src.GetActive()) == step then
    assert(find(task.text).isDone) find(task.text).Toggle(false) RunTimers() assert(not find(task.text).isDone)
end

-- looking ahead and back; the list jumps, and the numbers are Polestar's
P.GoToStep(1) RunTimers()
local _, ahead = Src.GetActive()
assert(ahead > step and P.GetState(0).problem) P.GetState(0).Repair() RunTimers()
assert(select(2, Src.GetActive()) == step and not P.GetState(0).problem)
local list = P.GetStepList()
for i, number in ipairs(list) do assert(number == i) end
P.SetStep(ahead) RunTimers() assert(select(2, Src.GetActive()) == ahead)
assert(E.StepNumber(E.GetStepIndex()) == ahead)
P.GoToStep(-1) RunTimers() assert(select(2, Src.GetActive()) == step)
for i = 1, #list do assert(P.GetStepText(i) ~= "") end
assert(select(2, P.GetStepText(step)) and not select(2, P.GetStepText(ahead)))

-- in a group: the place, and that of others in the same guide
do
    local A = GF.RouteAdapter
    local find = GF.Router.Find GF.Router.Find = function() return function() end end -- the ways do not matter here
    local own = assert(A.Place(), "no place") assert(own.guide:find("^%x+$") and own.step == step and own.total == #list and own.mark:find("^[%w_]*$"))
    assert(A.RefOfPlace(own).id == guide.id and A.FindPlace(own).ahead == 0 and A.FindPlace(own).isSame)
    local places = {}
    for i = step, math.min(#list, step + 25) do
        P.SetStep(i) RunTimers()
        if select(2, Src.GetActive()) == i then
            places[#places + 1] = A.Place() A.CurrentTasks()
            local found = A.FindPlace(places[#places]) assert(found.ahead == 0 and found.isSame and found.text and found.text ~= "", i)
        end
    end
    assert(#places > 5) P.SetStep(step) RunTimers()
    assert(A.FindPlace(places[4]).ahead == places[4].step - step and A.StepOf(A.FindPlace(places[4])) == places[4].step)
    assert(A.GoTo(places[4])) assert(A.FindPlace(places[4]).ahead == 0) P.SetStep(step) RunTimers()
    local out = assert(A.Outline()) assert(#out.quests > 10 and out.steps == #list and A.Outline() == out)
    -- the same guide as Polestar plans it for somebody with other quests: two steps put in, one left out
    local plain, get = E.GetGuide(), E.GetGuide
    local g = plain.base or plain
    local planned = setmetatable({ base = g, steps = {}, fromBase = {} }, { __index = g })
    local extra = { title = "Extra", goals = { { t = "accept", quest = 999999, title = "Extra" } } }
    for s, st in ipairs(g.steps) do
        if s == 3 then planned.steps[#planned.steps + 1] = extra end
        if s ~= 5 then planned.steps[#planned.steps + 1] = st planned.fromBase[s] = #planned.steps end
    end
    local index = E.GetStepIndex local at = 3
    E.GetGuide, E.GetStepIndex = function() return planned end, function() return at end
    local put = A.Place() assert(put.mark == "a999999" and put.line == 2, put.mark .. put.line)
    assert(A.FindPlace(put).isSame and A.FindPlace(put).ahead == 0)
    at = 6 local later = A.Place() assert(later.mark == "" and later.line == 6, later.line)
    at = 5 assert(A.Place().line == 4)
    local gone = A.FindPlace({ guide = own.guide, chapter = 1, line = 5, mark = "", step = 5, total = 9 }) assert(not gone.isSame and gone.ahead <= 0)
    assert(A.FindPlace({ guide = own.guide, chapter = 1, line = #g.steps + 1, mark = "", step = 5, total = 9 }).isSame)
    assert(tContains(A.Outline().quests, 999999))
    E.GetGuide, E.GetStepIndex = get, index
    assert(not A.FindPlace(put).isSame and A.Outline() ~= out and #A.Outline().quests == #out.quests)
    print("   group: " .. #places .. " steps found, " .. #out.quests .. " quests")
    -- side guides are recognised as well
    local side for _, ref in ipairs(refs) do side = side or ref.isSide and ref end
    if side then assert(A.RefOfPlace({ guide = A.Print(side), chapter = 1 }).id == side.id) end
    GF.Router.Find = find
end

-- window, arrow, tabs and buttons take it from there
SW.Read() SW.TidyUp() assert(SW.frame:IsShown() and SW.frame.name:GetText() ~= "" and not GF.Theme.isForeign)
T.Refresh() RunTimers()
local aim = P.GetAim()
assert(aim and T.Goal() and T.Goal().title == aim.title and T.Purpose().title == aim.title)
assert(math.abs(T.Goal().wx - aim.wx) < 0.01 and T.Goal().step == step)
player.wx, player.wy, player.instance = aim.wx + 300, aim.wy, aim.instance
T.Refresh() T.Look() RunTimers()
assert(T.stops[1])
-- the lines on the minimap are drawn again once the character has moved far enough to see it
do
    GF.RouteOverlay.Create()
    local draw, count = GF.RoutePainter.DrawLines, 0
    GF.RoutePainter.DrawLines = function(...) count = count + 1 return draw(...) end
    GF.RouteOverlay.DrawMinimap(1) assert(count == 1)
    player.wx = player.wx + 0.001 GF.RouteOverlay.DrawMinimap(1) assert(count == 1, "drawn for nothing")
    player.wx = player.wx + 20 GF.RouteOverlay.DrawMinimap(1) assert(count == 2, "the line stays behind")
    -- a short walk only pushes the drawing along: the character goes west (left), the ground right
    local surface for _, f in ipairs(ALL_FRAMES) do if f.parent == Minimap and f.scripts.OnUpdate and f.w == 1 then surface = f end end
    local function shift() local at = surface.points[#surface.points] return at[4], at[5] end
    local x, y = shift() assert(x == 0 and y == 0, "pushed after drawing anew")
    player.wx = player.wx + 0.5 GF.RouteOverlay.DrawMinimap(1) x, y = shift()
    assert(count == 2 and x > 0 and math.abs(y) < 1e-9, "the ground moves the wrong way") player.wx = player.wx - 0.5
    player.wx = player.wx - 20.001 GF.RoutePainter.DrawLines = draw
end
local list = GF.Tabs.List() assert(list[#list].id == guide.id)
for _, button in ipairs(P.GetButtons()) do assert(button.name ~= "" and button.attributes.type) end
GF.ActionBar.Read()

-- a step with the hearthstone has it as a button
do
    local view, spell, count = E.GetStepView, C_Item.GetItemSpell, C_Item.GetItemCount
    E.GetStepView = function() return { goals = { { t = "hearth", status = "active", index = 1 } } } end
    C_Item.GetItemSpell = function() return "Hearthstone" end C_Item.GetItemCount = function() return 1 end
    local now = GetTime GetTime = function() return now() + 100 end -- what was read before is old by then
    local buttons = P.GetButtons() GetTime = function() return now() + 200 end assert(#buttons == 1 and buttons[1].attributes.type == "item", #buttons)
    E.GetStepView, C_Item.GetItemSpell, C_Item.GetItemCount = view, spell, count P.GetButtons() GetTime = now
end

-- only the windows that double GuideFusion go away, and nothing is stored for it
for _, name in ipairs({ "PolestarGuideFrame", "PolestarNavArrow", "PolestarStepButton", "PolestarTargetRow1", "PolestarQuestRoom", "PolestarClassToast", "PolestarMapInfo", "PolestarFlightTimer", "PolestarArcadeOffer", "PolestarHearthButton", "PolestarQuestItemButton", "PolestarTargetButton", "PolestarTravelButton", "PolestarBagButton", "PolestarRareButton" }) do
    _G[name] = CreateFrame("Frame", nil, UIParent)
end
local pins, lines = {}, CreateFrame("Frame", nil, UIParent)
Polestar.Pins = { SetLayerVisible = function(name, isVisible) pins[name] = isVisible end }
Polestar.RouteLines = { GetWorldFrame = function() return lines end }
SW.TidyUp()
local function isAway(name) return _G[name]:GetParent() ~= UIParent end
assert(isAway("PolestarGuideFrame") and isAway("PolestarNavArrow") and isAway("PolestarStepButton") and isAway("PolestarTargetRow1"))
for _, name in ipairs({ "Hearth", "QuestItem", "Target", "Travel", "Bag" }) do assert(isAway("Polestar" .. name .. "Button"), name) end assert(not isAway("PolestarRareButton"))
assert(isAway("PolestarClassToast") and isAway("PolestarMapInfo") and isAway("PolestarFlightTimer") and isAway("PolestarArcadeOffer"))
assert(not isAway("PolestarQuestRoom") and not Polestar.Hidden() and pins["nav.goals"] == false and lines:GetAlpha() == 0)
-- its window and its arrow stay away, buttons and numbers come back where there are no own ones
S.Set("buttons", false) S.Set("useButtons", false) S.Set("worldRoute", false) S.Set("minimapRoute", false) SW.TidyUp()
assert(isAway("PolestarGuideFrame") and isAway("PolestarNavArrow") and not isAway("PolestarStepButton"))
assert(pins["nav.goals"] == true and lines:GetAlpha() == 1)
S.Set("buttons", true) S.Set("useButtons", true) S.Set("worldRoute", true) S.Set("minimapRoute", true) SW.TidyUp()

-- who started a guide last leads, no matter in which addon
Src.Settle()
if hasRXP then
    local rxp = Src.Get("restedxp")
    RXPNS.LoadGuide = function(_, loaded)
        RXPNS.currentGuide = RXPNS.ProcessGuideTable(RXPNS:FetchGuide(loaded))
        RXPCData.guideProgress = {}
        MESSAGES.RXP_GUIDE_LOADED()
    end
    RXPNS.GetGuideProgress = function() return 1 end
    local other = rxp.GetGuides()[1]
    local mine, state = E.GetGuide().id, Polestar.CharState() E.Goto(3) RunTimers() local step = E.GetStepIndex()
    assert(Src.Activate(other)) RunTimers() RunTimers()
    assert(Src.GetActive().id == other.id and E.GetGuide() == nil and P.GetActive() == nil, "a guide of Polestar runs on in the background") SW.Read()
    assert(not state.guide and #P.GetGuides() > 0 and P.ReadChapter(leveling[1]), "its data is gone as well")
    P.Wake() assert(state.guide == mine and state.tabs[state.activeTab] == mine, "the open guide is lost without GuideFusion")
    assert(Src.Activate(leveling[1].id == mine and leveling[1] or leveling[2].id == mine and leveling[2] or GF.Polestar.GetGuides()[1]) or true) RunTimers() RunTimers()
    if E.GetGuide().id ~= mine then E.SetGuide(mine) RunTimers() RunTimers() end
    assert(E.GetGuide().id == mine and Src.GetActive().sourceId == "polestar" and E.GetStepIndex() == step, "the step is lost")
    assert(Src.Activate(other)) RunTimers() RunTimers() assert(E.GetGuide() == nil and Src.GetActive().id == other.id)
    P.SetVisible(false, false, false, false, false) assert(Polestar.Get("qol.auctionBuys") == false, "the shopping list comes back")
    -- only the addon whose guide is followed accepts quests
    RXPNS.questAccept[999020] = { questId = 999020, step = { active = true, index = 1 } }
    assert(Polestar.Get("behavior.autoAccept") == false and RXPNS.QuestAutoAccept(999020) == true, "the unseen guide of Polestar accepts quests")
    E.SetGuide(mine) Src.Lead("polestar") assert(Polestar.Get("behavior.autoAccept") == true and not RXPNS.QuestAutoAccept(999020), "the unseen guide of RestedXP accepts quests")
    Src.Lead("restedxp") RXPNS.questAccept[999020] = nil
    assert(GF.RouteAdapter.Place() and #GF.ActionBar.use.signature >= 0)
    Src.Notice(rxp)
    E.SetGuide(leveling[1].id == guide.id and leveling[2].id or leveling[1].id) RunTimers() -- in Polestar's own menu
    assert(Src.GetActive().sourceId == "polestar" and GF.RouteAdapter.Place().guide == GF.RouteAdapter.Print(Src.GetActive()))
    -- every further step of the other addon changes nothing
    Src.Notice(rxp) assert(Src.GetActive().sourceId == "polestar")
    SW.Read() local open, active = GF.Tabs.List() assert(open[active].sourceId == "polestar")
    -- neither does its next guide, which it opens by itself; another one is the player's choice
    local open, after = rxp.GetActive, rxp.GetNext
    local fake = { id = "fake", sourceId = "restedxp", name = "Fake", group = "Fake", revision = "1", handle = other.handle }
    rxp.GetActive, rxp.GetNext = function() return fake, 1 end, function() return fake end
    Src.Notice(rxp) assert(Src.GetActive().sourceId == "polestar")
    fake = { id = "other", sourceId = "restedxp", name = "Other", group = "Fake", revision = "1", handle = other.handle }
    rxp.GetNext = function() return nil end
    Src.Notice(rxp) assert(GuideFusionRoutes.lead == "restedxp")
    rxp.GetActive, rxp.GetNext = open, after Src.Lead("polestar")
    assert(Src.Activate(other)) assert(Src.GetActive().sourceId == "restedxp")
end

-- the last step done: a word instead of an empty window
do
    local index, view = E.GetStepIndex, nil
    E.GetStepIndex = function() return view end
    local done = P.GetState(3)
    assert(done.steps[1].lines[1].text == GF.L.GUIDE_OVER and done.step == done.total and #done.following == 0)
    E.GetStepIndex = index
    do -- Polestar's own record of what is done gives the tick
        local mine, other = Src.GetActive(), nil
        for _, each in ipairs(GF.Sources.Get("polestar").GetGuides()) do if not other and each.id ~= mine.id then other = each end end
        local kept = Polestar.CharState().guideDone[other.id] Polestar.CharState().guideDone[other.id] = nil assert(not GF.Progress.HasEnded(other))
        Polestar.CharState().guideDone[other.id] = true assert(GF.Progress.IsCompleted(other), "no tick") Polestar.CharState().guideDone[other.id] = kept
    end
end

-- its notes at quests, its button in the quest details and its walking maps go along with what GuideFusion replaces
do
    local star = Polestar
    local guides, plan, data, nav = star.QuestGuides, star.RoutePlan, star.Data, star.Nav
    if type(plan) == "table" and plan.KeptFor then
        P.SetVisible(false, false, false, false, false)
        assert(plan.KeptFor(1) == nil)
    end
    assert(type(data) == "table" and type(data.Pack) == "function", "Polestar loads its parts in another way")
    P.SetVisible(false, false, false, false, false)
    local ok, why = data.Pack("Polestar_Nav") assert(ok == false and why == "disabled")
    -- the real button of Polestar, made under the mock of the quest details
    local header, button = QuestMapFrame.DetailsFrame.BackFrame, nil
    for _, f in ipairs(ALL_FRAMES) do
        if f.points and f.points[1] and f.points[1][2] == header.BackButton then button = f end
    end
    assert(button and button:GetParent() ~= header, "Polestar's button is still in the quest details")
    P.SetVisible(true, false, false, false, false) assert(button:GetParent() == header)
    P.SetVisible(false, false, false, false, false) assert(button:GetParent() ~= header)
    -- its mark on the flight map, asked for with the real function of Polestar
    assert(type(star.QoL) == "table" and type(star.QoL.On) == "function", "Polestar marks flights in another way")
    assert(star.QoL.On("flightHighlight") == false and type(star.QoL.On("flightAutoOpen")) == "boolean")
    local kept = star.Get star.Get = function() return true end
    assert(star.QoL.On("flightHighlight") == false)
    P.SetVisible(true, false, false, false, false) assert(star.QoL.On("flightHighlight") == true and star.Get("qol.flightAutoTake") and star.QoL.On("flightAutoTake") == false) star.Get = kept
    -- its sounds, with the real functions as well
    local played, sound, file = 0, PlaySound, PlaySoundFile
    PlaySound = function() played = played + 1 return true end PlaySoundFile = PlaySound
    star.PlaySound(1) star.PlaySoundFile("a") assert(played == 2, "Polestar plays sounds in another way")
    P.SetVisible(false, false, false, false, false)
    assert(star.PlaySound(1) == false and star.PlaySoundFile("a") == false and played == 2) PlaySound, PlaySoundFile = sound, file
    -- what it says by itself stays out of the chat, with its real functions
    local lines, chat = 0, DEFAULT_CHAT_FRAME DEFAULT_CHAT_FRAME = { AddMessage = function() lines = lines + 1 end }
    local function from(file, name) loadstring("Polestar." .. name .. "('text') return 1", "@Interface/AddOns/Polestar/" .. file)() local n = lines lines = 0 return n end
    for _, case in ipairs({ { "UI/GuideFrameBanner.lua", "Print" }, { "Core/Engine.lua", "Print" }, { "Core/Automation.lua", "Notice" }, { "QoL/Rewards.lua", "Notice" },
        { "Core/Automation.lua", "Print" }, { "Quests/Party.lua", "Print" }, { "Nav/Nav.lua", "Print" }, { "QoL/Vendor.lua", "Notice" }, { "Core/Closes.lua", "Print" } }) do
        assert(from(case[1], case[2]) == 0, case[1] .. " still talks")
        P.SetVisible(true, false, false, false, false) assert(from(case[1], case[2]) == 1, case[1]) P.SetVisible(false, false, false, false, false)
    end
    assert(from("QoL/Space.lua", "Print") == 1 and from("Core/Data.lua", "Print") == 1 and from("GroupFinder/UI/Widgets.lua", "Print") == 1)
    -- answers to a command are told, for a while
    do
        local clock, now = GetTime, GetTime() + 1000 GetTime = function() return now end
        assert(from("Core/Commands.lua", "Print") == 0) SlashCmdList.POLESTAR("nonsense") assert(lines > 0, "no answer") lines = 0
        assert(from("Core/Commands.lua", "Print") == 1) now = now + 11 assert(from("Core/Commands.lua", "Print") == 0) GetTime = clock
    end
    DEFAULT_CHAT_FRAME = chat
    -- nor does it write to the group; the lines of others go once all of them have GuideFusion
    do
        local members = GF.Party.members
        assert(star.Get("party.chat") == false and star.Get("party.chatLoot") == false and type(star.Get("ui.sounds")) == "boolean")
        GF.Party.members = { { hasAddon = true }, { hasAddon = false } } assert(not star.Get("party.chatHideOthers"))
        GF.Party.members = { { hasAddon = true } } assert(star.Get("party.chatHideOthers") == true) GF.Party.members = members
        P.SetVisible(true, false, false, false, false) assert(not star.Get("party.chatHideOthers")) P.SetVisible(false, false, false, false, false)
    end
    -- the menu of Esc: the button of Polestar, with its real code, makes room for the one of GuideFusion
    do
        local texts, hooks, layout = { "Options", "Shop", "AddOns" }, {}, {}
        local hook, hide, store, options = hooksecurefunc, HideUIPanel, BLIZZARD_STORE, GAMEMENU_OPTIONS
        BLIZZARD_STORE, GAMEMENU_OPTIONS = "Shop", "Options"
        hooksecurefunc = function(_, name, run) if name == "InitButtons" then hooks[#hooks + 1] = run end end
        GameMenuFrame = CreateFrame("Frame", nil, UIParent) GameMenuFrame.InitButtons = function() end
        for i, text in ipairs(texts) do
            local b = CreateFrame("Button", nil, GameMenuFrame) b.GetText = function() return text end b.layoutIndex = i b:SetSize(200, 36) layout[b] = true
        end
        GameMenuFrame.buttonPool = { EnumerateActive = function() return pairs(layout) end }
        local login LOAD_POLESTAR_MENU(function(run) login = run end) login() GF.GameMenu.Create() assert(#hooks == 2)
        local function openMenu() for _, run in ipairs(hooks) do run(GameMenuFrame) end end
        openMenu() local mine, its = GF.GameMenu.button, star.UI.GameMenu
        assert(mine:IsShown() and mine.layoutIndex > 2 and mine.layoutIndex < 3 and mine:GetWidth() == 200 and not its.Button(), "wrong buttons in the menu")
        local closed, window = 0, GF.MainWindow HideUIPanel = function(f) assert(f == GameMenuFrame) closed = closed + 1 end
        local wasShown = window.frame and window.frame:IsShown() if wasShown then window:Toggle() end
        mine.scripts.OnClick(mine) assert(closed == 1 and window.frame:IsShown()) if not wasShown then window:Toggle() end
        -- GuideFusion steps back: Polestar has its button again, and goes the next time
        P.SetVisible(true, false, false, false, false) openMenu() assert(its.Button() and its.Button():IsShown())
        P.SetVisible(false, false, false, false, false) openMenu() assert(not its.Button():IsShown() and mine:IsShown())
        for b in pairs(layout) do b.layoutIndex = nil end openMenu() assert(not mine:IsShown())
        hooksecurefunc, HideUIPanel, BLIZZARD_STORE, GAMEMENU_OPTIONS, GameMenuFrame = hook, hide, store, options, nil
    end
    -- its banner before a ship or the tram arrives, with the real check
    local shown, ns, nav = 0, star.GuideShown, star.Nav
    local notice, banner = nav.alerts.ShowNotice, nav.alerts.ShowBanner
    assert(type(nav.alerts.Check) == "function" and type(notice) == "function" and type(banner) == "function")
    star.GuideShown = function() shown = shown + 1 return false end star.Get = function() return true end
    nav.tick:Refresh() assert(shown == 0 and nav.alerts.Check() == false and notice("a", "b", 1) == false, "Polestar still announces the tram")
    P.SetVisible(true, false, false, false, false) nav.tick:Refresh() assert(shown == 1, "Polestar checks arrivals in another way")
    P.SetVisible(false, false, false, false, false) star.GuideShown, star.Get = ns, kept
    -- wanted again: loaded once and handed over
    star.Nav = star.Nav or {} local before = star.Nav.Path star.Nav.Path = nil
    Polestar_NavEngine = { Find = function() end, Cancel = function() end }
    P.SetVisible(false, true, false, false, false)
    assert(star.Nav.Path == Polestar_NavEngine)
    Polestar_NavEngine, star.Nav.Path = nil, before
    SW.TidyUp()
end

-- favorites: a star marks a guide, the category lists the marked ones below the titles of their addons
do
    local W, F = GF.MainWindow, GF.Favorites
    if not (W.frame and W.frame:IsShown()) then W:Toggle() end RunTimers()
    W:ShowCategory("favorites")
    assert(#W.list.rows == 1 and W.list.rows[1].isHint)
    assert(W.side.rows[3].text == GF.L.FAVORITES and W.side.rows[4].isDivider and not W.side.rows[4].onClick)
    local mine = P.GetGuides()[1] W:Open(mine, "guides") RunTimers()
    assert(W.starButton:IsShown() and W.corner:IsShown() and not F.Has(mine))
    W.starButton.scripts.OnClick(W.starButton) RunTimers()
    assert(F.Has(mine) and GuideFusionDB.favorites["polestar:" .. mine.id])
    local function starred() for _, r in ipairs(W.list.rows) do if r.action then return r end end end
    local titled = #GF.Origins.Split(Src.GetGuides()) > 1
    assert(#W.list.rows == (titled and 2 or 1) and (not titled or W.list.rows[1].text == "Polestar") and starred().action.icon == "star-on")
    local other = Src.Get("restedxp").GetGuides()[1]
    if other then
        F.Toggle(other) W:ShowCategory("favorites") assert(#W.list.rows == 5 and W.list.rows[1].isSource and W.list.rows[3].isGap)
        F.Toggle(other) W:ShowCategory("favorites")
    end
    starred().action.onClick() assert(not F.Has(mine) and W.list.rows[1].isHint)
    W:ShowCategory("all") W:Toggle()
end

-- recommended ones stand below their addons as well, each with a few
do
    local W, advise = GF.MainWindow, GF.Advisor.Recommend local all, unread = Src.GetGuides(), GF.Advisor.Unread
    GF.Advisor.Unread = function() return {} end
    GF.Advisor.Recommend = function() local list = {} for i, ref in ipairs(all) do list[i] = { ref = ref, low = 1, high = 9, total = 0 } end return list, 0 end
    if not W.frame:IsShown() then W:Toggle() end W:ShowCategory("recommended")
    local titles, guides = {}, 0 for _, r in ipairs(W.list.rows) do if r.isSource then titles[#titles + 1] = r elseif r.badge then guides = guides + 1 end end
    GF.Advisor.Recommend, GF.Advisor.Unread = advise, unread
    if #GF.Origins.Split(all) > 1 then assert(#titles == 2 and titles[1].text == "RestedXP" and titles[2].text == "Polestar" and tonumber(titles[2].tail) == 6)
    else assert(#titles == 0 and guides >= 12) end W:ShowCategory("recommended")
end
-- the menu: first the addons, then their series, then the chapters
do
    local rows, titled, sources = GF.GuideMenu.Rows(), false, {}
    for _, r in ipairs(rows) do if titled then sources[#sources + 1] = r end titled = titled or r.text == GF.L.ALL_GUIDES end
    if hasRXP and #Src.Get("restedxp").GetGuides() > 0 then
        assert(#sources == 2 and sources[1].text == "RestedXP" and sources[2].text == "Polestar")
        local series = sources[2].submenu() assert(#series > 3)
        for _, r in ipairs(series) do assert(r.submenu and not r.text:find("^Polestar")) end
        local chapters = series[1].submenu() assert(#chapters > 5 and chapters[1].badge and chapters[1].onClick)
        local count = 0 for _, r in ipairs(sources[1].submenu()) do count = count + #r.submenu() end
        assert(count == #Src.Get("restedxp").GetGuides())
        local menu = GF.GuideMenu GF.GuideMenu.Show() RunTimers()
        local function open(m, text) for _, b in ipairs(m.buttons) do if b:IsShown() and b.item.text == text then b:Click() return m.child end end error("no row " .. text) end
        menu.menu:ScrollTo(99) local second = open(menu.menu, "Polestar") local third = open(second, series[1].text)
        assert(second.frame:IsShown() and third.frame:IsShown() and #third.rows == #chapters) menu.menu:Hide()
    else
        assert(#sources > 3 and sources[1].submenu()[1].onClick, "one addon alone needs no level of its own")
    end
end

-- "Start guide" takes the place of the running guide, the plus beside it opens another tab
do
    local W, Tabs = GF.MainWindow, GF.Tabs
    if not W.frame:IsShown() then W:Toggle() end RunTimers()
    SW.Read() local count = #Tabs.List()
    local running, other = Src.GetActive(), nil
    for _, ref in ipairs(P.GetGuides()) do if not Tabs.Has(ref) and not ref.isSide then other = ref break end end
    W:ShowCategory("all") W:Open(running, "guides") RunTimers() assert(not W.tabButton:IsShown())
    W:Open(other, "guides") RunTimers()
    assert(W.startButton:IsShown() and W.tabButton:IsShown() and W.tabButton.style == "secondary")
    W.tabButton.scripts.OnClick(W.tabButton) RunTimers() SW.Read()
    assert(#Tabs.List() == count + 1 and Src.GetActive().id == other.id and Tabs.Has(running) and not W.tabButton:IsShown())
    local list, active = Tabs.List() assert(list[active].id == other.id)
    assert(Tabs.Close(active)) SW.Read() assert(#Tabs.List() == count)
    W:Toggle()
end

-- a version that has changed costs its guides, but never an error
do
    local view = E.GetStepView
    E.GetStepView = function() error("changed") end
    for _, f in ipairs({ P.GetState, P.GetGuides, P.GetButtons, P.GetAim }) do f(1) end
    assert(P.GetState(1))
    E.GetStepView = view
    local whole = Polestar
    Polestar = { On = whole.On, Guides = whole.Guides, Engine = { GetGuide = E.GetGuide }, Compat = whole.Compat }
    assert(not P.IsAvailable() and P.IsMismatched() and #P.GetGuides() == 0 and not P.GetActive() and not P.GetState(1))
    assert(not P.Activate(guide)) P.SetVisible(true, true, true, true, true) SW.Read() SW.TidyUp()
    Polestar = nil assert(not P.IsAvailable() and not P.IsMismatched())
    Polestar = whole assert(P.IsAvailable())
end
-- dynamic guides build on its steps: complete, without dead ends, and the same for the others in a group
do
    GF.Router.Find = function() return function() end end
    local I, R, A, G = GF.Ideal, GF.Routes, GF.RouteAdapter, GF.Recipe
    local done, log, goals, place, level = {}, {}, {}, nil, PLAYER.level
    if hasRXP then
        RXPNS.IsQuestTurnedIn, RXPNS.IsOnQuest, RXPNS.IsQuestComplete = function(id) return done[id] end, function(id) return log[id] end, function() return false end
    end
    C_QuestLog = setmetatable({
        IsQuestFlaggedCompleted = function(id) return done[id] == true end, IsOnQuest = function(id) return log[id] == true end,
        IsComplete = function() return false end, GetQuestObjectives = function(id)
            local list = {} for i = 1, 12 do list[i] = { text = "Goal", finished = goals[id .. ":" .. i] == true, numFulfilled = 0, numRequired = 1 } end return list
        end,
    }, { __index = C_QuestLog })
    local team = { level = PLAYER.level, facts = A.Facts(), Allows = function(ref) return A.Print(ref) ~= nil end, StartOf = function() end }
    local route
    I.Create({ target = PLAYER.level + 10, dungeons = {}, guides = true, team = team }, function() end, function(r, err) route = assert(r, err) end) RunTimers()
    local quests, conditions = 0, 0
    for _, entry in ipairs(route.entries) do
        quests, conditions = quests + #entry.step.turnins, conditions + #entry.step.conditions
        assert(entry.step.dungeon == nil or route.options.dungeons[entry.step.dungeon])
    end
    assert(quests > 60 and conditions > 0, quests .. " quests")
    -- others in the group make the same guide from their own Polestar
    local recipe = assert(G.Read(G.Write(route)))
    local prints, known = 0, A.Prints()
    for _, part in ipairs(recipe.chapters) do if part.guide and known[part.guide].sourceId == "polestar" then prints = prints + 1 end end
    assert(prints > 0 and G.Missing({ (next(known)) }) == 0)
    local again, co = nil, nil
    co = coroutine.create(function() again = G.Build(recipe, function() end) end)
    while coroutine.status(co) ~= "dead" do assert(coroutine.resume(co)) end
    assert(again and math.abs(#again.entries - #route.entries) <= #route.entries * .05, again and #again.entries .. " instead of " .. #route.entries or "nothing")
    print(("   dynamic: %d steps, %d quests, %d chapters of Polestar, %d steps in the group's guide"):format(#route.entries, quests, prints, #again.entries))
    if not hasRXP then
        local E, library = GF.Engine, GF.World.Library()
        library.GetPlayerWorldPosition = function() if place then return place.wx, place.wy, place.instance end end
        local items = {} GetItemCount = function(id) return items[id] or 0 end C_Item = setmetatable({ GetItemCount = GetItemCount }, { __index = C_Item })
        C_Map.GetBestMapForUnit = function() return nil end
        local function fire(event, ...) E.OnEvent(event, ...) RunTimers() end
        assert(R.Start(route)) RunTimers()
        local trainers = 0
        local function play()
            local steps = 0
            while true do
                local guide, at = E.currentGuide, E.GetGuideProgress()
                local step, before = guide.steps[at], guide.key .. at
                if step.completed and not guide.next and at == #guide.steps then break end
                for _, element in ipairs(step.elements) do
                    if E.currentGuide.key .. E.GetGuideProgress() ~= before then break end
                    local id, tag = element.questId, element.tag
                    if element.textOnly or element.completed or not tag then
                    elseif tag == "accept" then log[id] = true fire("QUEST_ACCEPTED", id)
                    elseif tag == "turnin" then
                        assert(log[id], ("turns in %d, which nobody gave: %s step %d"):format(id, guide.name, at))
                        log[id] = nil fire("QUEST_TURNED_IN", id) done[id] = true
                    elseif tag == "complete" then
                        assert(log[id] or done[id], ("works on %d, which nobody gave: %s step %d"):format(id, guide.name, at))
                        goals[id .. ":" .. element.obj] = true fire("QUEST_LOG_UPDATE")
                    elseif tag == "collect" then items[element.id] = element.qty fire("BAG_UPDATE_DELAYED")
                    elseif tag == "xp" then PLAYER.level = math.max(PLAYER.level, element.level) fire("PLAYER_LEVEL_UP")
                    elseif tag == "goto" then place = { wx = element.wx, wy = element.wy, instance = element.instance } fire("ZONE_CHANGED")
                    elseif tag == "fp" then fire("TAXIMAP_OPENED")
                    elseif tag == "home" then fire("HEARTHSTONE_BOUND")
                    elseif tag == "trainer" then trainers = trainers + 1 fire("TRAINER_CLOSED")
                    else error("cannot do " .. tag) end
                end
                assert(step.completed or E.currentGuide.key .. E.GetGuideProgress() ~= before, ("stuck at %s step %d"):format(guide.name, at))
                steps = steps + 1 assert(steps < 4000, "never ends")
            end
            print("   played " .. steps .. " steps to the end")
            return steps
        end
        play()
        A.Stop() RunTimers()

        -- a finished guide optimized: the same quests, less those the settings leave out
        done, log, goals, place = {}, {}, {}, nil
        PLAYER.level = level
        local first for _, ref in ipairs(leveling) do local low, high = A.Levels(ref) if low <= level and high > level then first = first or ref end end
        local own local before = 0 for _ in pairs(R.list) do before = before + 1 end
        R.Create(first, function() end, function(r, err) own = assert(r, err) end) RunTimers()
        local optional, group, inside = nil, nil, R.QuestsIn(own)
        for _, item in ipairs(own.dropped) do
            if item.reason == "optional" then optional = optional or item.id elseif item.reason == "group" then group = group or item.id end
            assert(not inside[item.id], item.id)
        end
        assert(#own.chapterNames > 3 and optional and group and R.HasGroupQuests(own), "nothing left to the player")
        R.AddQuest(own, optional) assert(R.QuestsIn(own)[optional], "optional quest stays out")
        R.RemoveQuest(own, optional) assert(not R.QuestsIn(own)[optional] and not own.options.drop[optional])
        own.options.groupQuests = true R.Replan(own) assert(R.QuestsIn(own)[group], "group quests stay out")
        own.options.groupQuests = nil R.Replan(own) assert(not R.QuestsIn(own)[group])
        local copy = R.Copy(own) R.Replan(copy) assert(#copy.entries == #own.entries)
        print(("   optimized: %s, %d chapters, %d steps, %d left out"):format(own.name, #own.chapterNames, #own.entries, #own.omitted))
        for _, name in ipairs({ "none", "green" }) do local n = #own.entries own.options.cut = name R.Replan(own) assert(name == "none" and #own.entries >= n or #own.entries <= n) end
        own.options.cut = "grey" R.Replan(own)
        assert(R.Start(own)) RunTimers() assert(Src.GetActive().sourceId == "restedxp") trainers = 0 play() assert(trainers > 0)
        A.Stop() RunTimers()
    end
end
print("   polestar: ok")
