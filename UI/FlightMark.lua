local _, ns = ...

local Theme, Trip = ns.Theme, ns.Trip

-- Marks on the open flight map where the way of the guide goes on.
---@class GFFlightMark
---@field frame Frame|table|nil
local FlightMark = {}
ns.FlightMark = FlightMark

local LOOK_SECONDS = 0.2
local SIZE, GLOW, LABEL_GAP = 30, 58, 4
local PULSE_SECONDS, PULSE_FROM, PULSE_TO = 0.8, 0.9, 0.3

---@type table|nil  runs while the map is open
local ticker

--- The button of a flight point on whichever flight map the game shows.
---@param slot number
---@return Frame|table|nil
local function buttonOf(slot)
    local button = TaxiFrame and TaxiFrame:IsShown() and _G["TaxiButton" .. slot]
    if button and button:IsShown() then
        return button
    end
    local map = FlightMapFrame
    if map and map:IsShown() and map.EnumeratePinsByTemplate then
        for pin in map:EnumeratePinsByTemplate("FlightMap_FlightPointPinTemplate") do
            if pin.taxiNodeData and pin.taxiNodeData.slotIndex == slot then
                return pin
            end
        end
    end
    return nil
end

local function create()
    local color = Theme.modes.fly
    local frame = CreateFrame("Frame", nil, UIParent)
    frame:SetSize(SIZE, SIZE)
    -- The button below keeps its clicks and its tooltip.
    frame:EnableMouse(false)
    local glow = Theme.Texture(frame, "BACKGROUND", Theme.Media("glow"), color)
    glow:SetSize(GLOW, GLOW)
    glow:SetPoint("CENTER")
    local ring = Theme.Texture(frame, "OVERLAY", Theme.Media("ring"), color)
    ring:SetAllPoints()
    frame.label = Theme.Text(frame, "heading", Theme.colors.bright)
    frame.label:SetPoint("BOTTOM", frame, "TOP", 0, LABEL_GAP)
    -- The map is light parchment, so the name needs a ground of its own.
    local ground = Theme.Texture(frame, "ARTWORK", nil, Theme.colors.shade)
    ground:SetColorTexture(0, 0, 0, 0.75)
    ground:SetPoint("TOPLEFT", frame.label, "TOPLEFT", -6, 3)
    ground:SetPoint("BOTTOMRIGHT", frame.label, "BOTTOMRIGHT", 6, -3)
    if glow.CreateAnimationGroup and ns.Settings.Get("motion") then
        local pulse = glow:CreateAnimationGroup()
        pulse:SetLooping("BOUNCE")
        local fade = pulse:CreateAnimation("Alpha")
        fade:SetFromAlpha(PULSE_FROM)
        fade:SetToAlpha(PULSE_TO)
        fade:SetDuration(PULSE_SECONDS)
        pulse:Play()
    end
    frame:Hide()
    return frame
end

--- Puts the mark where it belongs by now: the way may still be searched, and the map may move its buttons.
function FlightMark.Update()
    local board = Trip.NextRide()
    local slot, name = nil, nil
    if board and board.mode == "fly" and board.flight then
        slot, name = ns.Flights.SlotOf(board.flight)
    end
    local button = slot and buttonOf(slot)
    if not button then
        if FlightMark.frame then
            FlightMark.frame:Hide()
        end
        return
    end
    FlightMark.frame = FlightMark.frame or create()
    local frame = FlightMark.frame
    if frame.button ~= button or frame:GetParent() ~= button then
        frame.button = button
        frame:SetParent(button)
        frame:ClearAllPoints()
        frame:SetPoint("CENTER", button)
        frame:SetFrameLevel(button:GetFrameLevel() + 5)
    end
    -- Without the zone, which the map shows anyway.
    frame.label:SetText(name and name:match("^([^,]+),") or name or "")
    frame:Show()
end

function FlightMark.Create()
    local events = CreateFrame("Frame")
    events:RegisterEvent("TAXIMAP_OPENED")
    events:RegisterEvent("TAXIMAP_CLOSED")
    events:SetScript("OnEvent", function(_, event)
        if ticker then
            ticker:Cancel()
            ticker = nil
        end
        if event == "TAXIMAP_OPENED" then
            ticker = C_Timer.NewTicker(LOOK_SECONDS, FlightMark.Update)
        elseif FlightMark.frame then
            FlightMark.frame:Hide()
        end
    end)
end
