local _, ns = ...

local L, Theme, Journey, Sources, Geo = ns.L, ns.Theme, ns.Journey, ns.Sources, ns.Geo
local Routes, Adapter, Settings = ns.Routes, ns.RouteAdapter, ns.Settings

-- Adapting routes in the window: open, change, undo, save.
---@class GFMainWindow
local Window = ns.MainWindow

local MAX_MENU_QUESTS = 12
local MAX_LEVEL = ns.Composer.MAX_LEVEL
local CHOICE_INDENT = 24

---@param ref GFGuideRef
---@return boolean
local function isListed(ref)
    for _, other in ipairs(Sources.GetGuides()) do
        if other.id == ref.id then
            return true
        end
    end
    return false
end

--- Opens the editor for the shown guide. Own routes are edited, others copied first.
function Window:AdaptGuide()
    if not Sources.CanAdapt(self.ref) or self.isCreating then
        return
    end
    local existing = Routes.Of(self.ref)
    if existing then
        self:EditRoute(Routes.Copy(existing))
        return
    end
    self:SetPlaying(false)
    self:SetCompact(false)
    self.isCreating = true
    self.loader:Show(L.ADAPT, self.ref.name, 0, 1)
    self:RefreshControls()
    Routes.Create(self.ref, function(chapter)
        -- The number of chapters is unknown until the last one is read.
        self.loader:Show(L.ADAPT, L.LOADING:format(chapter), chapter, chapter + 2)
    end, function(route, err)
        self.isCreating = false
        self.loader:Finish()
        if route then
            self:EditRoute(route)
        else
            self:RefreshControls()
            self:Complain(L.READ_FAILED:format(tostring(err)))
        end
    end)
end

--- Whether the library shows the page on which a guide is made without picking one.
---@return boolean
function Window:IsIdealPage()
    return self.area == "library" and self.mode == "guides" and self.category == "ideal" and self.query == ""
end

---@return number
function Window:IdealTarget()
    return math.min(MAX_LEVEL, math.max(self.ideal.target, UnitLevel("player") + 1))
end

--- Picks dungeons in one go; also for those that only a higher goal brings into the list.
---@param isAll boolean  or only what is usual for the faction
function Window:PickDungeons(isAll)
    self.ideal.picks = {}
    for _, offer in ipairs(ns.Ideal.Dungeons(0, MAX_LEVEL)) do
        self.ideal.picks[offer.tag] = isAll or offer.isUsual
    end
end

--- The dungeons the guide shall visit.
---@return table<string, boolean>
function Window:IdealDungeons()
    ---@type table<string, boolean>
    local wanted = {}
    if self.ideal.dungeons then
        for _, offer in ipairs(ns.Ideal.Dungeons(UnitLevel("player"), self:IdealTarget())) do
            wanted[offer.tag] = self.ideal.picks and self.ideal.picks[offer.tag] or nil
        end
    end
    return wanted
end

--- Two quick answers, then every dungeon by itself.
---@param rows GFListRow[]
function Window:AddDungeonPicks(rows)
    local offers = ns.Ideal.Dungeons(UnitLevel("player"), self:IdealTarget())
    if #offers == 0 then
        rows[#rows + 1] = { text = L.IDEAL_NONE_FITS, isHint = true }
        return
    end
    if not self.ideal.picks then
        self:PickDungeons(false)
    end
    local picks = self.ideal.picks
    local isAll, isUsual, picked, usual = true, true, 0, 0
    for _, offer in ipairs(offers) do
        local isOn = picks[offer.tag] == true
        isAll, isUsual = isAll and isOn, isUsual and isOn == offer.isUsual
        picked, usual = picked + (isOn and 1 or 0), usual + (offer.isUsual and 1 or 0)
    end
    ---@param apply fun()
    ---@return fun()
    local function change(apply)
        return function()
            if not self.isCreating then
                apply()
                Settings.PlaySound("switch")
                self:ShowGuides()
            end
        end
    end
    local _, side = UnitFactionGroup("player")
    for _, quick in ipairs({
        { text = L.DUNGEONS_USUAL:format(side or ""), isOn = isUsual, count = usual, isAll = false },
        { text = L.DUNGEONS_ALL, isOn = isAll, count = #offers, isAll = true },
    }) do
        rows[#rows + 1] = {
            text = quick.text, tail = tostring(quick.count), indent = CHOICE_INDENT, icon = quick.isOn and "dot" or "ring",
            iconColor = quick.isOn and Theme.colors.accent or Theme.colors.muted,
            onClick = change(function() self:PickDungeons(quick.isAll) end),
        }
    end
    if picked == 0 then
        rows[#rows + 1] = { text = L.IDEAL_NO_DUNGEON, isHint = true }
    end
    for _, offer in ipairs(offers) do
        local isOn = picks[offer.tag] == true
        rows[#rows + 1] = {
            text = offer.name, tail = offer.low .. "-" .. offer.high, indent = CHOICE_INDENT,
            note = not offer.isUsual and L.DUNGEON_UNUSUAL or nil, icon = isOn and "box-on" or "box",
            iconColor = isOn and Theme.colors.accent or Theme.colors.muted,
            onClick = change(function() picks[offer.tag] = not isOn end),
        }
    end
end

--- Alone or together with others.
---@param rows GFListRow[]
function Window:AddGroupChoices(rows)
    local wish = self.ideal
    ---@param key "isParty"|"isShared"|"groupQuests"|"skipCollect"
    ---@param text string
    ---@param note string
    ---@param onChange fun(isOn: boolean)|nil
    local function switch(key, text, note, onChange)
        local isOn = wish[key]
        rows[#rows + 1] = {
            text = text, note = note, icon = isOn and "box-on" or "box",
            iconColor = isOn and Theme.colors.accent or Theme.colors.muted,
            onClick = function()
                if not self.isCreating then
                    wish[key] = not isOn
                    if onChange then
                        onChange(not isOn)
                    end
                    Settings.PlaySound("switch")
                    self:ShowGuides()
                end
            end,
        }
    end
    rows[#rows + 1] = { text = L.IDEAL_GROUP, isSection = true }
    local hasData = ns.QuestData.IsAvailable()
    if hasData and #ns.Party.members > 0 then
        switch("isShared", L.IDEAL_SHARED, L.IDEAL_SHARED_NOTE, function(isOn)
            wish.isParty = isOn or wish.isParty
        end)
        if wish.isShared then
            rows[#rows + 1] = { text = L.IDEAL_SHARED_NOTE, isHint = true }
            ns.Party.Ask()
            for _, member in ipairs(ns.Party.members) do
                local common = ns.Party.CommonWith(member)
                local text = not member.hasAddon and L.PARTY_NO_ADDON or not member.hasData and L.PARTY_NO_DATA
                    or common and L.PARTY_COMMON:format(common) or L.PARTY_ASKING
                rows[#rows + 1] = { text = ("%s, %s: %s"):format(member.shown, L.PARTY_LEVEL:format(member.level), text), isHint = true }
            end
        end
    end
    if hasData and not (wish.isShared and #ns.Party.members > 0) then
        switch("isParty", L.IDEAL_PARTY, L.IDEAL_PARTY_NOTE, function(isOn)
            wish.groupQuests, wish.skipCollect = isOn, isOn
        end)
    end
    switch("groupQuests", L.IDEAL_GROUP_QUESTS, L.IDEAL_GROUP_QUESTS_NOTE)
    if hasData and wish.isParty then
        switch("skipCollect", L.IDEAL_SKIP_COLLECT, L.IDEAL_SKIP_COLLECT_NOTE)
        rows[#rows + 1] = { text = L.IDEAL_SKIP_COLLECT_NOTE, isHint = true }
    end
end

--- What the guide should be like. The dungeons come last, their list can be long.
---@return GFListRow[]
function Window:IdealRows()
    local level, wish = UnitLevel("player"), self.ideal
    if level >= MAX_LEVEL then
        return { { text = L.IDEAL_MAX, isHint = true } }
    end
    self.goalSlider:SetGoal(level, self:IdealTarget())
    ---@type GFListRow[]
    local rows = { { text = L.IDEAL_GOAL, isSection = true }, { text = "", control = self.goalSlider.frame, span = 2 } }
    ---@param title string
    ---@param key "dungeons"|"guides"
    ---@param answers { text: string, value: boolean, note: string|nil }[]
    local function ask(title, key, answers)
        rows[#rows + 1] = { text = title, isSection = true }
        for _, answer in ipairs(answers) do
            local isOn = wish[key] == answer.value
            rows[#rows + 1] = {
                text = answer.text, icon = isOn and "dot" or "ring",
                iconColor = isOn and Theme.colors.accent or Theme.colors.muted,
                onClick = function()
                    if wish[key] ~= answer.value and not self.isCreating then
                        wish[key] = answer.value
                        Settings.PlaySound("switch")
                        self:ShowGuides()
                    end
                end,
            }
            -- What the picked answer means stands below it, not only in a tooltip.
            rows[#rows + 1] = isOn and answer.note and { text = answer.note, isHint = true } or nil
        end
    end
    local titles = ns.Sources.BaseTitles()
    local names = titles[1]
    for i = 2, #titles do
        names = i == #titles and L.LIST_AND:format(names, titles[i]) or names .. ", " .. titles[i]
    end
    if ns.QuestData.IsAvailable() and not names then
        rows[#rows + 1] = { text = L.IDEAL_ALONE_NOTE, isHint = true }
    elseif ns.QuestData.IsAvailable() then
        ask(L.IDEAL_BASE, "guides", {
            { text = L.IDEAL_MIXED, value = true, note = L.IDEAL_MIXED_NOTE:format(names) },
            { text = L.IDEAL_PURE, value = false, note = L.IDEAL_PURE_NOTE:format(names) },
        })
    else
        rows[#rows + 1] = { text = L.IDEAL_BASE, isSection = true }
        rows[#rows + 1] = { text = L.IDEAL_NEEDS_DATA, isHint = true }
    end
    self:AddGroupChoices(rows)
    ask(L.DUNGEONS, "dungeons", {
        { text = L.WITHOUT_DUNGEONS, value = false },
        { text = L.WITH_DUNGEONS, value = true, note = L.IDEAL_DUNGEONS_NOTE },
    })
    if wish.dungeons then
        self:AddDungeonPicks(rows)
    end
    return rows
end

--- Makes a guide for the character and opens it for a last look.
function Window:CreateIdeal()
    if self.isCreating or UnitLevel("player") >= MAX_LEVEL then
        return
    end
    ---@type GFTeam|nil
    local team
    if self.ideal.isShared and #ns.Party.members > 0 then
        local problem
        team, problem = ns.Party.Team()
        if not team then
            ns.Party.Ask(true)
            self:Complain(problem == "alone" and L.PARTY_ALONE or L.PARTY_WAITING)
            return
        end
    end
    self.isCreating = true
    self.loader:Show(L.IDEAL_TITLE, L.IDEAL_GUIDES, 0, 1)
    self:RefreshControls()
    ns.Ideal.Create({
        target = self:IdealTarget(), dungeons = self:IdealDungeons(),
        guides = self.ideal.guides or not ns.QuestData.IsAvailable(),
        team = team, isParty = self.ideal.isParty or team ~= nil, groupQuests = self.ideal.groupQuests, skipCollect = self.ideal.skipCollect,
    }, function(text, done, total)
        self.loader:Show(L.IDEAL_TITLE, text, done, total)
    end, function(route, err)
        self.isCreating = false
        self.loader:Finish()
        if not route then
            self:RefreshControls()
            self:Complain(tostring(err))
            return
        end
        self:EditRoute(route)
        self.panel.isDirty = true -- it took a while, so leaving asks first
        if route.reach < self:IdealTarget() then
            ns.Notice.Fail(L.IDEAL_SHORT:format(route.reach))
        end
    end)
end

---@param route GFRoute
function Window:EditRoute(route)
    self:SetPlaying(false)
    self:SetCompact(false)
    self.panel:SetRoute(route)
    self.mode = "route"
    self:PreviewRoute()
    self.list:ScrollTo(0)
end

--- Left column: settings of the route.
function Window:ShowRoute()
    if not self.panel.route then
        return
    end
    self.mode = "route"
    self.list:SetRows(self.panel:Rows(), self.panel.tab == "omitted" and "omitted" or self.panel.query ~= "" and "search" or "route")
    if self.panel.isNewSearch then
        self.panel.isNewSearch = false
        if self.panel.query ~= "" or self.panel.tab == "omitted" then
            self.list:ScrollTo(0)
        end
    end
    self:RefreshControls()
end

--- Length of the route, compared with the guide it was made from.
---@param route GFRoute
---@return string
local function lengthOf(route)
    local count, difference = #route.entries, #route.entries - #route.steps
    local text = L.ROUTE_COUNT:format(count)
    if route.isComposed then
        return text .. "  ·  " .. L.IDEAL_TO:format(route.reach)
    end
    if difference ~= 0 then
        text = text .. ", " .. (difference > 0 and L.THAN_GUIDE_MORE or L.THAN_GUIDE_LESS):format(math.abs(difference))
    end
    return text
end

--- Shows the adapted route on map and tree.
---@param places number[]|nil  steps (uid) to go to, the first one that is on the map
function Window:PreviewRoute(places)
    local route = self.panel.route
    self:ClearGoal()
    self.time, self.stationIndex = 0, nil
    self.canvas:SetNote("")
    local journey = Journey.Build(Adapter.Preview(route), Geo.MapName)
    if places and #places > 0 then
        ---@type table<number, number>
        local nodeOf = {}
        for i, node in ipairs(journey.nodes) do
            nodeOf[node.uid] = i -- the last point of a step is where it happens
        end
        for _, uid in ipairs(places) do
            if nodeOf[uid] then
                self.time = journey.timeline[nodeOf[uid]]
                break
            end
        end
    end
    self:ShowJourney(journey)
    self:ShowRoute()
    self:SetTitle(Theme.RouteName(route.name))
    self.series:SetText(lengthOf(route))
    if not self.journey then
        self.canvas:SetMessage(L.ROUTE_EMPTY)
    end
end

--- The shown step and those behind it, for finding the place again after a change.
---@param entries GFPlanEntry[]
---@return number[] uids
function Window:PlacesFrom(entries)
    local node = self.goal and self.journey and self.journey.nodes[self.goal]
    ---@type number[]
    local places = {}
    for _, entry in ipairs(node and entries or {}) do
        if #places > 0 or entry.step.uid == node.uid then
            places[#places + 1] = entry.step.uid
        end
    end
    return places
end

--- Shows what a change did: goes to the first new step and says how many came or went.
---@param before GFRoute
---@param text string
function Window:OnRouteChanged(before, text)
    local route = self.panel.route
    ---@type table<number, boolean>
    local known = {}
    for _, entry in ipairs(before.entries) do
        known[entry.step.uid] = true
    end
    ---@type number[]
    local places = {}
    for _, entry in ipairs(route.entries) do
        if not known[entry.step.uid] then
            places[#places + 1] = entry.step.uid
        end
    end
    for _, uid in ipairs(self:PlacesFrom(before.entries)) do
        places[#places + 1] = uid
    end
    self:PreviewRoute(places)

    local difference = #route.entries - #before.entries
    if difference ~= 0 then
        text = text .. ", " .. (difference > 0 and L.MORE_STEPS or L.LESS_STEPS):format(math.abs(difference))
    end
    ns.Notice.Tell("route", L.ROUTE_CHANGED, text, L.UNDO, function()
        if self.panel.route == route then
            local undone = self:PlacesFrom(route.entries)
            self.panel.route = before
            self:PreviewRoute(undone)
            ns.Notice.Tell("route", L.ROUTE_CHANGED, L.UNDONE)
        end
    end)
end

--- Menu of the quests at a place, each can be taken out of the route.
---@param nodes GFNode[]
function Window:ShowRemoveMenu(nodes)
    local route = self.panel.route
    if not route then
        return
    end
    ---@type table<number, boolean>
    local uids = {}
    for _, node in ipairs(nodes) do
        uids[node.uid] = true
    end
    ---@type GFMenuRow[]
    local rows = { { text = L.TAKE_OUT } }
    for i, id in ipairs(Routes.QuestsAt(route, uids)) do
        if i <= MAX_MENU_QUESTS then
            rows[i + 1] = {
                text = ns.RoutePanel.QuestName(id),
                onClick = function() self.panel:Remove(id) end,
            }
        end
    end
    if #rows == 1 then
        rows[1] = { text = L.NOTHING_TO_REMOVE }
    end
    self.menu:Show(rows)
end

--- Takes the shown goal out of the route. Asks which quest if there are several.
function Window:RemoveGoal()
    local node = self.goal and self.journey and self.journey.nodes[self.goal]
    if not node then
        return
    end
    local quests = Routes.QuestsAt(self.panel.route, { [node.uid] = true })
    if #quests == 1 then
        self.panel:Remove(quests[1])
    elseif #quests == 0 then
        ns.Notice.Fail(L.NOTHING_TO_REMOVE)
    else
        self:ShowRemoveMenu({ node })
    end
end

--- Closes the editor without saving.
---@param mode "guides"|"stations"|"dungeons"|nil
function Window:LeaveRoute(mode)
    self.panel:SetRoute(nil)
    ns.Notice.Forget()
    if self.ref and not isListed(self.ref) then
        self.ref = nil -- the deleted route
    end
    self.mode = mode or "guides"
    if self.ref then
        self:Open(self.ref, self.mode)
    else
        self:ShowJourney(nil)
        self:ClearGoal()
        self:SetTitle("")
        self.canvas:SetMessage(L.PICK_GUIDE)
        self:ShowGuides()
    end
end

--- Saves the route and hands it to the guide addon.
---@param isBeside boolean|nil  in a new tab, the running guide keeps its own
function Window:StartRoute(isBeside)
    local route = self.panel.route
    local ok, err
    if isBeside then
        ok, err = ns.Tabs.Open(ns.RouteAdapter.RefOf(route, 1), function() return Routes.Start(route) end)
    else
        ok, err = Routes.Start(route)
    end
    if not ok then
        self:Complain(tostring(err))
        return
    end
    Settings.PlaySound("start")
    self.panel:SetRoute(nil)
    ns.Notice.Forget()
    if route.share and #ns.Party.members > 0 then
        local isSent = ns.Party.Share(route)
        if isSent then
            ns.Notice.Tell("people", L.PARTY_TITLE, L.PARTY_SENT)
            ns.Sync.Start()
        else
            ns.Notice.Fail(L.PARTY_NOT_SENT)
        end
    end
    local active = Sources.GetActive()
    if active then
        self.expanded[active.group] = true
        self:Open(active)
    end
end

-- Guides in common are only known a moment after the question.
ns.Party.OnChange(function()
    local window = ns.MainWindow
    if window.frame and window.frame:IsShown() and window.ideal.isShared and window:IsIdealPage() and not window.isCreating then
        window:ShowGuides()
    end
end)
