local _, ns = ...

local L, Theme, Motion, Settings, Floating = ns.L, ns.Theme, ns.Motion, ns.Settings, ns.Floating
local Party = ns.Party

-- Somebody made a guide for the group: take it over or not. Nothing happens without a yes.
---@class GFOfferPopup
---@field frame Frame|table|nil
---@field offer GFOffer|nil      the one shown
---@field isBuilding boolean
local OfferPopup = { isBuilding = false }
ns.OfferPopup = OfferPopup

local WIDTH, PADDING, ICON, GAP, BUTTON_WIDTH = 340, 18, 34, 12, 120
local GUARD_SECONDS = 0.6

local readyAt = 0

function OfferPopup.Close()
    OfferPopup.offer, OfferPopup.isBuilding = nil, false
    if OfferPopup.frame then
        OfferPopup.frame:Hide()
    end
end

local function create()
    local frame = CreateFrame("Frame", "GuideFusionOffer", UIParent, "BackdropTemplate")
    OfferPopup.frame = frame
    frame:SetFrameStrata("DIALOG")
    frame:SetSize(WIDTH, 170)
    Theme.Panel(frame, Theme.colors.background)
    Theme.Shadow(frame)
    Theme.Border(frame)
    local facets = Theme.Facets(frame, 64, 0.4)
    facets:SetPoint("TOPLEFT", 1, -1)
    facets:SetPoint("TOPRIGHT", -1, -1)
    frame.growsDown = true
    Floating.Attach(frame, "offer", { "CENTER", 0, 200 })
    frame:SetScript("OnHide", Floating.Drop)
    frame.title = Theme.Text(frame, "small", Theme.colors.accent)
    frame.title:SetPoint("TOPLEFT", PADDING, -PADDING)
    frame.sign = Theme.Texture(frame, "ARTWORK", Theme.Media("route"), Theme.colors.accent)
    frame.sign:SetSize(ICON, ICON)
    frame.sign:SetPoint("TOPLEFT", PADDING, -PADDING - 24)
    frame.text = Theme.Text(frame, "body", Theme.colors.text)
    frame.text:SetPoint("TOPLEFT", frame.sign, "TOPRIGHT", GAP, 0)
    frame.text:SetWidth(WIDTH - PADDING * 2 - ICON - GAP)
    frame.text:SetWordWrap(true)
    frame.bar = Theme.Bar(frame, WIDTH - PADDING * 2, 3)
    frame.bar:SetPoint("BOTTOMLEFT", PADDING, PADDING + 12)
    frame.accept = Theme.Button(frame, BUTTON_WIDTH, function() OfferPopup.Accept() end)
    frame.accept:SetPoint("BOTTOMLEFT", PADDING, PADDING)
    frame.accept.SetLabel(L.PARTY_ACCEPT)
    frame.decline = Theme.Button(frame, BUTTON_WIDTH, function() OfferPopup.Decline() end)
    frame.decline.SetStyle("secondary")
    frame:Hide()
end

---@param text string
---@param canAccept boolean
---@param isBusy boolean
local function fill(text, canAccept, isBusy)
    local frame = OfferPopup.frame
    frame.text:SetText(text)
    frame.accept:SetShown(canAccept)
    frame.decline:SetShown(not isBusy)
    frame.decline.SetLabel(canAccept and L.PARTY_DECLINE or L.PARTY_CLOSE)
    frame.decline:ClearAllPoints()
    if canAccept then
        frame.decline:SetPoint("LEFT", frame.accept, "RIGHT", 8, 0)
    else
        frame.decline:SetPoint("BOTTOMLEFT", PADDING, PADDING)
    end
    frame.bar:SetShown(isBusy)
    frame:SetHeight(PADDING * 3 + 24 + math.max(ICON, frame.text:GetStringHeight()) + frame.accept:GetHeight())
end

--- Shows what was offered, as soon as the character does not fight.
function OfferPopup.Check()
    if OfferPopup.isBuilding then
        return
    end
    local offer = Party.offer
    if not offer or InCombatLockdown() then
        if not offer and OfferPopup.offer or InCombatLockdown() then
            OfferPopup.Close()
        end
        return
    elseif offer == OfferPopup.offer then
        return
    end
    if not OfferPopup.frame then
        create()
    end
    OfferPopup.offer = offer
    local frame, recipe = OfferPopup.frame, offer.recipe
    frame.title:SetText(offer.isUpdate and L.PARTY_OFFER_UPDATE or L.PARTY_OFFER)
    local text = offer.isUpdate and L.PARTY_OFFER_UPDATE_TEXT:format(offer.from.shown)
        or L.PARTY_OFFER_TEXT:format(offer.from.shown, recipe.level, recipe.target)
    if offer.problem then
        text = text .. "\n\n" .. Theme.InColor(offer.problem == "data" and L.PARTY_NEEDS_DATA or L.PARTY_NEEDS_GUIDES, Theme.colors.hint)
    end
    fill(text, offer.problem == nil, false)
    readyAt = GetTime() + GUARD_SECONDS
    frame:Show()
    Motion.Fade(frame, 0, 1)
    Settings.PlaySound("notice")
end

function OfferPopup.Decline()
    if GetTime() >= readyAt then
        if Party.offer == OfferPopup.offer then
            Party.Decline()
        end
        OfferPopup.Close()
    end
end

function OfferPopup.Accept()
    if GetTime() < readyAt or not Party.offer then
        return
    end
    OfferPopup.isBuilding = true
    fill(L.PARTY_BUILDING, false, true)
    OfferPopup.frame.bar:SetShare(0)
    Party.Accept(function(done, total)
        OfferPopup.frame.bar:SetShare(done / math.max(1, total))
    end, function(route, err)
        OfferPopup.isBuilding = false
        if route then
            Settings.PlaySound("start")
            OfferPopup.Close()
        else
            fill(tostring(err), false, false)
        end
    end)
end

Party.OnChange(OfferPopup.Check)
local events = CreateFrame("Frame")
events:RegisterEvent("PLAYER_REGEN_DISABLED")
events:RegisterEvent("PLAYER_REGEN_ENABLED")
events:SetScript("OnEvent", function(_, event)
    if event == "PLAYER_REGEN_ENABLED" then
        OfferPopup.Check()
    elseif not OfferPopup.isBuilding then
        OfferPopup.Close()
    end
end)
