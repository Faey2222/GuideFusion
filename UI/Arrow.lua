local _, ns = ...

local L, Theme, Trip, Settings, Floating = ns.L, ns.Theme, ns.Trip, ns.Settings, ns.Floating

-- Points along the walking path to the current goal, not straight through the hill.
---@class GFArrow
---@field frame Frame|table|nil
local Arrow = {}
ns.Arrow = Arrow

local SIZE, WIDTH, TEXT_GAP = 54, 240, 4
local TEXT_SECONDS = 0.2
-- Radians. Less cannot be seen.
local SMALLEST_TURN = 0.002
-- The crystal has colours of its own and more pictures in bronze and red, the simple arrow is tinted.
---@type table<string, { media: string, size: number }>
local STYLES = {
    crystal = { media = "arrow-crystal", size = 64 },
    simple = { media = "arrow", size = SIZE },
}
local RUN_SPEED = 7
-- Once there the sign stays until the character has really left again.
local ARRIVED_YARDS, LEFT_YARDS = 12, 17
-- Seconds after which most of a turn is done. The way ahead bends in small jumps and is
-- followed slowly; the character's own turns are followed almost at once.
local WAY_SECONDS, TURN_SECONDS = 0.22, 0.05
-- Below this the measured speed says nothing about the time still needed.
local MIN_SPEED = 2
-- The simple arrow stays blue while the direction is about right (share of half a turn), goes
-- over to amber and is red when the goal lies behind.
local BLUE_UNTIL, AMBER_AT = 0.08, 0.33
-- Bronze is too close to amber, there the arrow goes straight over to red.
local RED_AT = 0.5
local AMBER, RED = { 1, 0.72, 0.16 }, { 1, 0.24, 0.2 }
---@type table<GFTravelMode, boolean>
local RIDES = { fly = true, hearth = true, ship = true, death = true }

--- "1:20" or "12 s".
---@param seconds number
---@return string
function Arrow.FormatTime(seconds)
    if seconds >= 60 then
        return ("%d:%02d"):format(math.floor(seconds / 60), math.floor(seconds % 60))
    end
    return ("%d s"):format(math.ceil(seconds))
end

--- One line for a goal, without inline icons.
---@param node GFNode
---@return string
function Arrow.GoalText(node)
    for _, text in ipairs({ node.title or "", node.text or "" }) do
        for line in text:gsub("|T.-|t", ""):gmatch("[^\n]+") do
            line = strtrim(line)
            if line ~= "" then
                return ns.Names.Translate(line)
            end
        end
    end
    return Theme.SignText(node)
end

function Arrow.Create()
    local frame = CreateFrame("Button", "GuideFusionArrow", UIParent)
    frame.belongsToGuide = true
    frame:SetSize(SIZE, SIZE)
    frame:SetFrameStrata("MEDIUM")
    frame.shadow = Theme.Texture(frame, "BACKGROUND", Theme.Media("arrow-halo"), Theme.colors.shade)
    frame.shadow:SetPoint("CENTER", 0, -2)
    frame.shadow:SetSize(SIZE * 1.3, SIZE * 1.3)
    frame.arrow = Theme.Texture(frame, "ARTWORK", Theme.Media("arrow"), Theme.colors.accent)
    frame.arrow:SetPoint("CENTER")
    frame.arrow:SetSize(SIZE, SIZE)
    frame.medal = Theme.Medal(frame)
    frame.medal:SetPoint("CENTER")
    ---@param role GFTextRole
    ---@param color GFColor
    ---@param above Frame|table
    ---@return FontString|table
    local function text(role, color, above)
        local line = Theme.Text(frame, role, color)
        line:SetJustifyH("CENTER")
        line:SetWidth(WIDTH)
        line:SetPoint("TOP", above, "BOTTOM", 0, -TEXT_GAP)
        line:SetShadowColor(0, 0, 0, 1)
        line:SetShadowOffset(1, -1)
        return line
    end
    frame.way = text("heading", Theme.colors.bright, frame)
    frame.goal = text("body", Theme.colors.text, frame.way)
    frame.goal:SetWordWrap(true)
    frame.goal:SetMaxLines(2)

    frame:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    frame:SetScript("OnClick", function(_, button)
        if button == "RightButton" then
            if not Trip.corpse then
                Trip.SetTarget(nil)
            end
        else
            ns.MainWindow:Toggle()
        end
    end)
    frame:SetScript("OnEnter", function()
        local goal = Trip.Purpose()
        if goal then
            ns.Tip:SetOwner(frame, "ANCHOR_RIGHT")
            Theme.AddNodeLines(ns.Tip, goal)
            ns.Tip:AddLine(Trip.target and not Trip.corpse and L.ARROW_TARGET_HINT or L.ARROW_HINT, unpack(Theme.guide.muted, 1, 3))
            ns.Tip:Show()
        end
    end)
    frame:SetScript("OnLeave", function() ns.Tip:Hide() end)
    Floating.Attach(frame, "arrow", { "TOP", 0, -140 })
    Arrow.frame = frame
    frame:Hide()

    -- An own driver, because a hidden frame gets no updates.
    local driver, clock = CreateFrame("Frame"), TEXT_SECONDS
    driver:SetScript("OnUpdate", function(_, elapsed)
        clock = clock + elapsed
        local isDue = clock >= TEXT_SECONDS
        if isDue then
            clock = 0
        end
        Arrow.Update(isDue, elapsed)
    end)
    Arrow.Refresh()
end

---@param turn number  radians between the way and where the character looks
---@return number r
---@return number g
---@return number b
local function directionColor(turn)
    local blue = Theme.guide.accent
    if Settings.Get("arrowColor") == "colorPlain" then
        return blue[1], blue[2], blue[3]
    end
    local off = math.abs(math.atan2(math.sin(turn), math.cos(turn))) / math.pi
    local r, g, b
    if Theme.isForeign then
        r, g, b = ns.Motion.Blend(blue, RED, math.min(1, math.max(0, (off - BLUE_UNTIL) / (RED_AT - BLUE_UNTIL))))
    elseif off < AMBER_AT then
        r, g, b = ns.Motion.Blend(blue, AMBER, math.max(0, (off - BLUE_UNTIL) / (AMBER_AT - BLUE_UNTIL)))
    else
        r, g, b = ns.Motion.Blend(AMBER, RED, (off - AMBER_AT) / (1 - AMBER_AT))
    end
    local brightest = math.max(r, g, b) -- a mix of two colours is duller than either
    return r / brightest, g / brightest, b / brightest
end

--- Gives an arrow the chosen shape.
---@param frame Frame|table  with arrow and shadow
function Arrow.Dress(frame)
    local style = STYLES[Settings.Get("arrowStyle")]
    frame.shadow:SetTexture(Theme.Media(style.media .. "-halo"))
    frame.arrow:SetSize(style.size, style.size)
    frame.shadow:SetSize(style.size * 1.3, style.size * 1.3)
end

--- Picture and colour of an arrow that points somewhere.
---@param frame Frame|table
---@param turn number
---@param isDead boolean|nil  red, wherever it points
local function tint(frame, turn, isDead)
    local style = Settings.Get("arrowStyle")
    local tone = isDead and "-red" or Theme.isForeign and "-bronze" or ""
    local media = STYLES[style].media .. (style == "crystal" and tone or "")
    if frame.media ~= media then
        frame.media = media
        frame.arrow:SetTexture(Theme.Media(media))
    end
    if style == "simple" and isDead then
        frame.arrow:SetVertexColor(unpack(Theme.kinds.corpse))
    elseif style == "simple" then
        frame.arrow:SetVertexColor(directionColor(turn))
    else
        frame.arrow:SetVertexColor(1, 1, 1)
    end
end

--- Lets an arrow point somewhere, for examples.
---@param frame Frame|table  with arrow and shadow
---@param turn number  radians against the clock
function Arrow.Turn(frame, turn)
    frame.arrow:SetRotation(turn)
    frame.shadow:SetRotation(turn)
    tint(frame, turn)
end

function Arrow.Refresh()
    if Arrow.frame then
        Floating.Scale(Arrow.frame)
        local style, frame = STYLES[Settings.Get("arrowStyle")], Arrow.frame
        Arrow.Dress(frame)
        frame.way:SetPoint("TOP", frame, "BOTTOM", 0, -TEXT_GAP - (style.size - SIZE) / 2)
        Arrow.frame.way:SetShown(Settings.Get("arrowText") or Settings.Get("arrowTime"))
        Arrow.frame.goal:SetShown(Settings.Get("arrowText"))
        Arrow.Update(true)
    end
end

---@type number|nil, number|nil  shown directions, nil while there is no arrow
local shownWay, shownFacing
---@type GFNode|nil
local arrivedAt
-- Where the character stood and looked when the arrow last came to rest.
---@type GFPathPoint|nil, number|nil, number|nil
local restingAt, restingFacing, restingRevision

--- The same turn, the shorter way round.
---@param angle number
---@return number
local function shorter(angle)
    return math.atan2(math.sin(angle), math.cos(angle))
end

--- Moves an angle a part of the shorter way round to another one.
---@param from number
---@param to number
---@param seconds number
---@param elapsed number
---@return number
local function follow(from, to, seconds, elapsed)
    return from + shorter(to - from) * (1 - math.exp(-elapsed / seconds))
end

---@param withText boolean
---@param elapsed number|nil  since the last frame; without, the arrow points there at once
function Arrow.Update(withText, elapsed)
    local frame = Arrow.frame
    local riding = Trip.Riding()
    local goal = Settings.Get("arrow") and (riding or Trip.Waypoint())
    local player = goal and Trip.PlayerPoint()
    local facing = player and ns.Plain(GetPlayerFacing())
    local isHidden = not (goal and player and facing)
        or not Trip.corpse and (ns.StepWindow.isSmall or Settings.Get("arrowCombat") and InCombatLockdown())
    if isHidden then
        frame:Hide()
        shownWay, shownFacing = nil, nil
        return
    end
    -- Nothing has changed since the arrow came to rest.
    if elapsed and not withText and restingAt and restingAt.wx == player.wx and restingAt.wy == player.wy
        and restingFacing == facing and restingRevision == Trip.revision and frame:IsShown() then
        return
    end
    restingAt = nil
    local aim, yards, isStraight = Trip.Aim(player)
    -- A flight master or dock on the way is walked to like any other place.
    local isElsewhere = riding ~= nil or not yards or RIDES[goal.mode] and isStraight
    local hasArrived = not isElsewhere and yards < (arrivedAt == goal and LEFT_YARDS or ARRIVED_YARDS)
    arrivedAt = hasArrived and goal or nil
    local showsSign = isElsewhere or hasArrived
    if frame.showsSign ~= showsSign then
        frame.showsSign = showsSign
        frame.arrow:SetShown(not showsSign)
        frame.shadow:SetShown(not showsSign)
        frame.medal:SetShown(showsSign)
    end
    if showsSign then
        shownWay, shownFacing = nil, nil
        local icon, color = Theme.Sign(goal)
        frame.medal:SetSign(SIZE * 0.72, icon, color, hasArrived and Theme.colors.bright or nil)
    else
        -- World x grows to the west; angles count from north over west, like the facing.
        local way = math.atan2(aim.wx - player.wx, aim.wy - player.wy)
        shownWay = elapsed and shownWay and follow(shownWay, way, WAY_SECONDS, elapsed) or way
        shownFacing = elapsed and shownFacing and follow(shownFacing, facing, TURN_SECONDS, elapsed) or facing
        local wayLeft, facingLeft = shorter(way - shownWay), shorter(facing - shownFacing)
        local isResting = math.abs(wayLeft) < SMALLEST_TURN and math.abs(facingLeft) < SMALLEST_TURN
        if isResting then
            shownWay, shownFacing = shownWay + wayLeft, shownFacing + facingLeft
            restingAt, restingFacing, restingRevision = player, facing, Trip.revision
        end
        local turn = shownWay - shownFacing
        if isResting or not frame.turn or math.abs(frame.turn - turn) > SMALLEST_TURN then
            frame.turn = turn
            frame.arrow:SetRotation(turn)
            frame.shadow:SetRotation(turn)
        end
        tint(frame, turn, goal == Trip.corpse)
    end
    if withText then
        frame.goal:SetText(Arrow.GoalText(goal ~= Trip.Goal() and goal or Trip.Purpose() or goal))
        if isElsewhere then
            frame.way:SetText(RIDES[goal.mode] and L["MODE_" .. goal.mode] or Trip.IsSearching() and L.SEARCHING_WAY or L.FAR_AWAY)
        elseif hasArrived and goal == Trip.corpse then
            frame.way:SetText(goal.isReleased and L.CORPSE_REVIVE or L.CORPSE_RELEASE)
        elseif hasArrived and goal == Trip.Goal() and Trip.IsAhead() then
            frame.way:SetText(L.NO_PLACE)
        elseif hasArrived then
            frame.way:SetText(goal.kind == "travel" and L["MODE_" .. goal.mode] or L.ARRIVED)
        else
            frame.way:SetText(Arrow.WayText(yards, Settings.Get("arrowTime")))
        end
    end
    frame:Show()
end

--- "320 m  0:45": distance and the time it takes at the current speed.
---@param yards number
---@param withTime boolean
---@return string
function Arrow.WayText(yards, withTime)
    local text = L.YARDS:format(yards)
    if withTime then
        local speed = ns.Plain(GetUnitSpeed("player"))
        speed = speed and speed > MIN_SPEED and speed or RUN_SPEED
        text = text .. "   |cff9e9eb8" .. Arrow.FormatTime(yards / speed) .. "|r"
    end
    return text
end
Settings.OnChange(Arrow.Refresh)
