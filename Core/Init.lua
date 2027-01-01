local addonName, ns = ...

GuideFusionDB = GuideFusionDB or {}

function GuideFusion_Toggle()
    ns.MainWindow:Toggle()
end

function GuideFusion_ToggleSteps()
    ns.Settings.Set("tracker", not ns.Settings.Get("tracker"))
end

function GuideFusion_ShowTargets()
    ns.TargetMenu.Show()
end

BINDING_HEADER_GUIDEFUSION = "GuideFusion"
BINDING_NAME_GUIDEFUSION_TOGGLE = ns.L.TOGGLE_WINDOW
BINDING_NAME_GUIDEFUSION_STEPS = ns.L.TOGGLE_STEPS
BINDING_NAME_GUIDEFUSION_TARGETS = ns.L.SERVICES

SLASH_GUIDEFUSION1 = "/gf"
SLASH_GUIDEFUSION2 = "/guidefusion"
SlashCmdList.GUIDEFUSION = function(text)
    local command = strtrim(text or ""):lower()
    if command == "install" or command == "install check" then
        if command == "install check" then
            ns.DungeonIndex.Forget()
            ns.Setup.isChecking = false -- also while it is just at it
        end
        ns.Setup.Open()
    elseif command == "arrow" then
        for _, line in ipairs(ns.Trip.Explain()) do
            print("|cff18D2FFGuideFusion|r " .. line)
        end
    else
        GuideFusion_Toggle()
    end
end

local FOLLOW_SECONDS = 0.3
-- RestedXP restores its guide a moment after the login.
local LOGIN_SECONDS = 4
-- By then every addon has opened the guide of the last time.
local SETTLE_SECONDS = 15
local isFollowPending = false

local loader = CreateFrame("Frame")
loader:RegisterEvent("ADDON_LOADED")
loader:RegisterEvent("PLAYER_LOGIN")
loader:SetScript("OnEvent", function(self, event, name)
    if event == "PLAYER_LOGIN" then
        ns.Flights.Create()
        ns.RouteOverlay.Create()
        ns.MinimapButton.Create()
        ns.GameMenu.Create()
        ns.Arrow.Create()
        ns.FlightMark.Create()
        ns.StepWindow.Create()
        ns.ActionBar.Create()
        ns.GroupWindow.Create()
        ns.Trip.Refresh()
        C_Timer.After(SETTLE_SECONDS, function()
            ns.Sources.Settle()
            if ns.Polestar.IsMismatched() then
                print("|cff18d2ffGuideFusion|r: " .. ns.L.POLESTAR_MISMATCH)
            end
        end)
        -- Counted now, the recommendations are there at once later on.
        C_Timer.After(LOGIN_SECONDS * 2, function()
            ns.Progress.Read(ns.Advisor.Unread(ns.Sources.GetGuides(), UnitLevel("player")))
        end)
        ns.Setup.OnLogin()
        if ns.Settings.Get("openOnLogin") and not ns.Setup.IsWanted() then
            C_Timer.After(LOGIN_SECONDS, function()
                if not (ns.MainWindow.frame and ns.MainWindow.frame:IsShown()) then
                    ns.MainWindow:Toggle()
                end
            end)
        end
        return
    end
    if name ~= addonName then
        return
    end
    self:UnregisterEvent("ADDON_LOADED")
    GuideFusionDB = GuideFusionDB or {}
    for _, source in ipairs(ns.Sources.list) do
        source.OnGuideChanged(function()
            ns.Sources.Notice(source)
            local window = ns.MainWindow
            if window.frame and window.frame:IsShown() then
                window:RefreshControls()
            end
            ns.Trip.Refresh()
        end)
        source.OnStepChanged(function()
            ns.QuestItems.Learn()
            ns.Trip.Refresh()
            -- One step often activates several others with it.
            if not isFollowPending then
                isFollowPending = true
                C_Timer.After(FOLLOW_SECONDS, function()
                    isFollowPending = false
                    ns.MainWindow:Follow()
                end)
            end
        end)
    end
end)
