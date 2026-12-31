local _, ns = ...

local Theme, Trip = ns.Theme, ns.Trip

-- Marks on the open flight map where the way of the guide goes on.
---@class GFFlightMark
---@field frame Frame|table|nil
local FlightMark = {}
ns.FlightMark = FlightMark

local LOOK_SECONDS = 0.2
-- A filled badge from the outside in: dark edge, bright rim, ground and sign. A bare ring was lost on the map.
local SIZE, RIM, GROUND, SIGN = 42, 38, 31, 23
local GLOW, LABEL_GAP = 96, 5
local PULSE_SECONDS, PULSE_FROM, PULSE_TO = 0.8, 1, 0.45
-- A ring that runs outwards again and again.
local WAVE_SECONDS, WAVE_SCALE = 1.4, 2.2

-- Later than this after opening the map nobody expects to take off by itself any more.
local AUTO_SECONDS = 3
---@type number|nil  when the map was opened, as long as the flight may still be taken by itself
local openedAt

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

--- Lets the glow breathe and a ring run outwards, which catches the eye on a full map.
---@param glow table
---@param wave table
local function animate(glow, wave)
    local pulse = glow:CreateAnimationGroup()
    pulse:SetLooping("BOUNCE")
    local breath = pulse:CreateAnimation("Alpha")
    breath:SetFromAlpha(PULSE_FROM)
    breath:SetToAlpha(PULSE_TO)
    breath:SetDuration(PULSE_SECONDS)
    pulse:Play()
    local spread = wave:CreateAnimationGroup()
    spread:SetLooping("REPEAT")
    local grow = spread:CreateAnimation("Scale")
    if grow.SetScaleFrom then
        grow:SetScaleFrom(1, 1)
        grow:SetScaleTo(WAVE_SCALE, WAVE_SCALE)
    else
        grow:SetScale(WAVE_SCALE, WAVE_SCALE)
    end
    grow:SetDuration(WAVE_SECONDS)
    local fade = spread:CreateAnimation("Alpha")
    fade:SetFromAlpha(1)
    fade:SetToAlpha(0)
    fade:SetDuration(WAVE_SECONDS)
    spread:Play()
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
    local wave = Theme.Texture(frame, "BORDER", Theme.Media("ring"), Theme.colors.bright)
    wave:SetSize(SIZE, SIZE)
    wave:SetPoint("CENTER")
    ---@param size number
    ---@param media string
    ---@param tint GFColor
    ---@param level number
    local function layer(size, media, tint, level)
        local texture = Theme.Texture(frame, "OVERLAY", Theme.Media(media), tint)
        texture:SetDrawLayer("OVERLAY", level)
        texture:SetSize(size, size)
        texture:SetPoint("CENTER")
    end
    layer(SIZE, "disc", Theme.colors.sunken, 1)
    layer(RIM, "disc", Theme.colors.bright, 2)
    layer(GROUND, "disc", color, 3)
    layer(SIGN, "flight", Theme.colors.sunken, 4)
    frame.label = Theme.Text(frame, "heading", Theme.colors.bright)
    frame.label:SetPoint("BOTTOM", frame, "TOP", 0, LABEL_GAP)
    -- The map is light parchment, so the name needs a ground of its own.
    local ground = Theme.Texture(frame, "ARTWORK", nil, Theme.colors.shade)
    ground:SetColorTexture(0, 0, 0, 0.75)
    ground:SetPoint("TOPLEFT", frame.label, "TOPLEFT", -6, 3)
    ground:SetPoint("BOTTOMRIGHT", frame.label, "BOTTOMRIGHT", 6, -3)
    if glow.CreateAnimationGroup and ns.Settings.Get("motion") then
        animate(glow, wave)
    end
    frame:Hide()
    return frame
end

--- Only for players who switched it on: takes the marked flight, once for each time the map is opened.
---@param slot number
local function takeOff(slot)
    if not openedAt or not ns.Settings.Get("flightAuto") then
        return
    end
    local isInTime = GetTime() - openedAt <= AUTO_SECONDS
    openedAt = nil
    if isInTime and not IsShiftKeyDown() and (ns.Plain(TaxiNodeCost(slot)) or 0) <= (ns.Plain(GetMoney()) or 0) then
        TakeTaxiNode(slot)
    end
end

--- Puts the mark where it belongs by now: the way may still be searched, and the map may move its buttons.
function FlightMark.Update()
    -- A paused guide shows no way, and takes no flight by itself either.
    local board = not ns.StepWindow.isSmall and Trip.NextRide() or nil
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
    takeOff(slot --[[@as number]])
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
        openedAt = event == "TAXIMAP_OPENED" and not IsShiftKeyDown() and GetTime() or nil
        if event == "TAXIMAP_OPENED" then
            ticker = C_Timer.NewTicker(LOOK_SECONDS, FlightMark.Update)
        elseif FlightMark.frame then
            FlightMark.frame:Hide()
        end
    end)
end
