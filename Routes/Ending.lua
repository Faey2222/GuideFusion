local _, ns = ...

local L, Adapter, Routes = ns.L, ns.RouteAdapter, ns.Routes
local Tabs, Settings, Sources = ns.Tabs, ns.Settings, ns.Sources

-- Closes a guide made by GuideFusion once its last step is done, and says so. The guide addon
-- would stay at that step. Guides of other addons go on by themselves. Where RestedXP fails to, this helps out.
---@class GFEnding
local Ending = {}
ns.Ending = Ending

-- Looked at now and then: the guide addon does not tell when its last step is done.
local LOOK_SECONDS = 1
---@type string|nil  id of the route that was over at the last look
local over

---@param route GFRoute
---@return boolean
local function isOfJournal(route)
    return route.origin ~= nil and route.origin:find("^journal:") ~= nil
end

---@param ref GFGuideRef
---@param isGone boolean  the route was deleted
local function refreshWindow(ref, isGone)
    local window = ns.MainWindow
    if not window.frame then
        return
    elseif isGone and window.ref and window.ref.id == ref.id then
        window:LeaveRoute("guides")
    elseif window.frame:IsShown() and window.mode == "guides" and not window.panel.route then
        window:ShowGuides()
    end
end

---@param route GFRoute
---@param ref GFGuideRef
local function close(route, ref)
    if ns.Sync.isLeader then
        ns.Sync.Stop() -- the group is not to be led into the guide of the next tab
    end
    ns.StepWindow.ForgetProgress()
    ns.Progress.MarkCompleted(route)
    Tabs.Sync()
    Tabs.Finish(ref.id)
    if Adapter.Progress() == route.id then
        Adapter.Stop()
    end
    -- Own guides stay in the lists, those of the journal are made anew each time.
    if isOfJournal(route) then
        ns.DungeonJournal.Renew(route)
    end
    ns.Trip.Refresh()
    refreshWindow(ref, isOfJournal(route))
    if not ns.Engine.IsActive() then
        Settings.PlaySound("finished") -- the own engine has played it already
    end
    local following = Sources.GetActive()
    local own = following and Routes.Of(following)
    local name = own and own.name or following and following.name
    ns.Notice.Announce("done", L.GUIDE_DONE, ns.Theme.RouteName(route.name),
        name and L.GUIDE_DONE_NEXT:format(ns.Theme.RouteName(name)) or L.GUIDE_DONE_NOTE)
end

--- Looks whether the running guide is over. Not in combat, and not while it is being edited.
function Ending.Look()
    local id = Adapter.Progress()
    local route = id and Routes.list[id]
    local isOver = route and Adapter.HasEnded()
    -- Seen twice: the last tick should be visible, and after the login the quests are known a little late.
    if not isOver or over ~= id then
        over = isOver and id or nil
        return
    end
    local ref = Sources.GetActive()
    local edited = ns.MainWindow.frame and ns.MainWindow.panel.route
    if InCombatLockdown() or not ref or Routes.Of(ref) ~= route or edited and edited.id == id then
        return
    end
    over = nil
    close(route, ref)
end

---@type string|nil  id of the guide the player was told about
local told

--- RestedXP is done with the last step but stayed there: opens the guide after it, or says that there is none.
function Ending.Leave()
    local ref = Sources.GetActive()
    local source = ref and Sources.Get(ref.sourceId)
    if not ref or not source or not source.IsOver or not source.IsOver() then
        told = nil
        return
    elseif InCombatLockdown() or told == ref.id then
        return
    end
    ns.QuestItems.Learn()
    local following, own = source.GetNext(ref), Routes.Of(ref)
    local hasGoneOn = following and following.id ~= ref.id and source.Activate(following)
    if own then
        return -- the next chapter is open, and the end of the last one is looked after above
    end
    Settings.PlaySound("finished")
    if following and hasGoneOn then
        ns.Notice.Announce("done", L.GUIDE_DONE, ns.Theme.RouteName(ref.name), L.GUIDE_DONE_NEXT:format(ns.Theme.RouteName(following.name)))
    else
        told = ref.id
        local name = source.NextName and source.NextName(ref)
        ns.Notice.Announce("done", L.GUIDE_DONE, ns.Theme.RouteName(ref.name), name and L.GUIDE_DONE_MISSING:format(name) or L.GUIDE_OVER,
            false, L.MORE_RECOMMENDED, function() ns.MainWindow:OpenRecommended() end)
    end
    ns.StepWindow.Read()
    ns.Trip.Refresh()
end

local events = CreateFrame("Frame")
events:RegisterEvent("PLAYER_LOGIN")
events:SetScript("OnEvent", function()
    C_Timer.NewTicker(LOOK_SECONDS, function()
        Ending.Look()
        Ending.Leave()
    end)
end)
