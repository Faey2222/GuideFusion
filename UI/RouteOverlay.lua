local _, ns = ...

local L, Theme, Geo, Trip, Settings = ns.L, ns.Theme, ns.Geo, ns.Trip, ns.Settings
local Painter, Shape = ns.RoutePainter, ns.Shape

-- Shows the way ahead with its goals on the minimap and on the game's world map. Only
-- adds own child frames, so it cannot disturb Blizzard's code.
---@class GFRouteOverlay
local Overlay = {}
ns.RouteOverlay = Overlay

local FRAME_SECONDS = 1 / 20
-- A minimap that turns with the character shows every delay, so there the line follows faster.
local TURN_SECONDS = 1 / 40
-- While the character walks, the finished drawing is pushed along. Only after so many pixels
-- its ends at the rim are off far enough to draw it anew.
local PUSH_PIXELS = 3
-- Turning it by less than this cannot be seen.
local STEPS_PER_RADIAN = 300
-- The route ends a little inside the minimap's border.
local MINIMAP_EDGE = 0.93
-- Yards before and after a corner that may be rounded: true to the way on the minimap,
-- more generous on the world map, where 40 yards are a few pixels.
-- Radius around the character that stays free, so the game's arrow is not covered.
local FREE_RADIUS = 11
-- The game draws the group on the minimap itself, below everything an addon can add. So the
-- route leaves a gap around each of them.
local MEMBER_RADIUS = 8
local MINIMAP_REACH, WORLD_REACH = 10, 40
local SIGN_SIZE = { minimap = 15, world = 14 }
local CURRENT_SCALE, HALO_SCALE, PULSE_RATE = 1.2, 2, 3
-- The game lays the explored parts of a map over its picture, at about this level. Our
-- signs go where the game puts its own places: above that, below the player's arrow.
local WORLD_LEVEL, WORLD_LEVEL_TYPE = 2020, "PIN_FRAME_LEVEL_AREA_POI"
-- Signs closer than their size would cover each other.
local SIGN_DISTANCE = 0.75
-- Shown diameter in yards per zoom step, for clients without C_Minimap.GetViewRadius.
local ZOOM_YARDS = { [0] = 466.7, 400, 333.3, 266.7, 200, 133.3 }

---@class GFSurface
---@field name "minimap"|"world"
---@field frame Frame|table
---@field painter GFRoutePainter
---@field paths GFPixelPath[]
---@field count number
---@field signs table[]
---@field face GFFace
---@field look GFRouteLook
---@field state string|nil
---@field isTurning boolean|nil   the minimap turns with the character
---@field drawnAt GFPathPoint|nil  where the character stood
---@field east number|nil           pixels the drawing has been pushed since then
---@field north number|nil
---@field clock number

---@param name "minimap"|"world"
---@param parent Frame|table
---@param levels number  above the parent
---@return GFSurface
local function newSurface(name, parent, levels)
    local frame = CreateFrame("Frame", nil, parent)
    frame:SetAllPoints()
    frame:SetFrameLevel(parent:GetFrameLevel() + levels)
    frame:EnableMouse(false)
    ---@type GFSurface
    local surface = {
        name = name, frame = frame, painter = Painter.New(frame), paths = {}, count = 0, signs = {},
        face = { radius = 0 }, look = Painter.Look(name), clock = 0,
    }
    surface.halo = Theme.Texture(frame, "OVERLAY", Theme.Media("glow"), Theme.colors.accent)
    surface.halo:SetBlendMode("ADD")
    surface.halo:Hide()
    return surface
end

--- Projects the legs ahead to pixels.
---@param surface GFSurface
---@param reach number
---@param place fun(point: GFPathPoint): number|nil, number|nil
---@param isWanted fun(leg: GFTripLeg): boolean
local function layOut(surface, reach, place, isWanted)
    surface.count = 0
    ---@param leg GFTripLeg
    ---@return GFPixelPath
    local function newPath(leg)
        surface.count = surface.count + 1
        local path = surface.paths[surface.count] or { xs = {}, ys = {} }
        surface.paths[surface.count] = path
        path.n, path.mode, path.isCurrent = 0, leg.mode, leg.isCurrent
        path.isFromPlayer, path.isForeign = leg.isFromPlayer, Theme.isForeign
        path.isToCorpse = Trip.corpse ~= nil
        return path
    end
    for _, leg in ipairs(Trip.legs) do
        if isWanted(leg) then
            local path = newPath(leg)
            for _, point in ipairs(leg.mode == "walk" and Shape.Round(leg.points, reach) or leg.points) do
                local x, y = place(point)
                if x and y then
                    path.n = path.n + 1
                    path.xs[path.n], path.ys[path.n] = x, y
                elseif path.n > 0 then
                    path = newPath(leg)
                end
            end
        end
    end
end

---@param surface GFSurface
---@param index number
---@return table
local function getSign(surface, index)
    local sign = surface.signs[index]
    if sign then
        return sign
    end
    sign = Theme.Medal(surface.frame, "Button")
    sign:SetFrameLevel(surface.frame:GetFrameLevel() + 2)
    if surface.name == "world" then
        sign.belongsToGuide = true
        sign:SetScript("OnEnter", function()
            ns.Tip:SetOwner(sign, "ANCHOR_RIGHT")
            Theme.AddNodeLines(ns.Tip, sign.stop.node)
            if sign.stop.node.step > 0 then
                ns.Tip:AddLine(L.CLICK_SHOW, unpack(Theme.guide.muted, 1, 3))
            end
            ns.Tip:Show()
        end)
        sign:SetScript("OnLeave", function() ns.Tip:Hide() end)
        sign:SetScript("OnClick", function()
            if sign.stop.node.step > 0 then
                ns.MainWindow:ShowStep(sign.stop.node.step)
            end
        end)
    else
        sign:EnableMouse(false) -- the minimap's own tooltips stay reachable
    end
    surface.signs[index] = sign
    return sign
end

--- Puts signs on the goals. The current one waits at the edge while it is too far away.
---@param surface GFSurface
---@param place fun(point: GFPathPoint): number|nil, number|nil
local function placeSigns(surface, place)
    local used, taken = 0, {}
    local isWanted = Settings.Get(surface.name .. "Signs")
    local size = SIGN_SIZE[surface.name] * Settings.Get(surface.name .. "Size") / 100
    local face = surface.face
    surface.halo:Hide()
    for _, stop in ipairs(isWanted and Trip.stops or {}) do
        if surface.name == "minimap" and not stop.isCurrent then
            break
        end
        local x, y = place(stop.node)
        local isOutside = x and y and not Painter.IsOnFace(face, x, y)
        local isAtRim = isOutside and stop.isCurrent and surface.name == "minimap"
        if isAtRim then
            local share = face.halfHeight and face.radius / math.max(math.abs(x), math.abs(y))
                or face.radius / math.sqrt(x * x + y * y)
            x, y, isOutside = x * share, y * share, false
        end
        local isFree = x ~= nil and not isOutside
        for _, other in ipairs(isFree and taken or {}) do
            local gap = size * SIGN_DISTANCE
            if (other[1] - x) ^ 2 + (other[2] - y) ^ 2 < gap * gap then
                isFree = false
            end
        end
        if isFree then
            used = used + 1
            taken[used] = { x, y }
            local sign = getSign(surface, used)
            local icon, color = Theme.Sign(stop.node)
            local shown = stop.isCurrent and size * CURRENT_SCALE or size
            sign.stop = stop
            sign:SetSign(shown, icon, color, stop.isCurrent and Theme.colors.bright or nil)
            sign:SetAlpha(surface.look.alpha * (stop.isCurrent and 1 or math.max(0.6, surface.look.later)))
            sign:SetFrameLevel(surface.frame:GetFrameLevel() + (stop.isCurrent and 3 or 2))
            sign:ClearAllPoints()
            sign:SetPoint("CENTER", isAtRim and surface.frame:GetParent() or surface.frame, "CENTER", x, y)
            sign:Show()
            if stop.isCurrent then
                surface.halo:ClearAllPoints()
                surface.halo:SetPoint("CENTER", isAtRim and surface.frame:GetParent() or surface.frame, "CENTER", x, y)
                surface.halo:SetVertexColor(color[1], color[2], color[3], surface.look.alpha)
                surface.haloSize = shown * HALO_SCALE
                surface.halo:SetSize(surface.haloSize, surface.haloSize)
                surface.halo:Show()
            end
        end
    end
    for i = used + 1, #surface.signs do
        surface.signs[i]:Hide()
    end
end

---@param surface GFSurface
---@param elapsed number
---@param hasMoved boolean  the ground moved, so everything on it has to follow at once
local function animate(surface, elapsed, hasMoved)
    surface.clock = surface.clock + elapsed
    local isDue = surface.clock >= FRAME_SECONDS and Painter.IsMoving(surface.look)
    if not (hasMoved or isDue) then
        return
    end
    surface.clock = 0
    surface.painter:DrawMarks(surface.paths, surface.count, surface.look, surface.face, GetTime())
    if surface.haloSize and surface.look.isFlowing then
        local size = surface.haloSize * (1 + 0.14 * math.sin(GetTime() * PULSE_RATE))
        surface.halo:SetSize(size, size)
    end
end

---@param surface GFSurface
local function clear(surface)
    if surface.state then
        surface.state, surface.count = nil, 0
        surface.painter:DrawLines(surface.paths, 0, surface.look, surface.face)
        surface.painter:DrawMarks(surface.paths, 0, surface.look, surface.face, 0)
        surface.halo:Hide()
        for _, sign in ipairs(surface.signs) do
            sign:Hide()
        end
    end
end

---@type GFSurface|nil
local minimap

---@return number yards
local function viewRadius()
    local radius = C_Minimap and C_Minimap.GetViewRadius and ns.Plain(C_Minimap.GetViewRadius())
    if radius then
        return radius
    end
    return (ZOOM_YARDS[Minimap:GetZoom()] or ZOOM_YARDS[0]) / 2
end

---@param leg GFTripLeg
---@return boolean
local function isActive(leg)
    -- Up close only the way the character is on right now helps, everything else is a tangle.
    return leg.isFromPlayer == true
end

--- Where the others in the group stand.
---@param instance number
---@return GFPathPoint[]
local function membersOf(instance)
    ---@type GFPathPoint[]
    local members = {}
    local lib = IsInGroup() and ns.World.Library()
    local prefix, count = "party", 4
    if IsInRaid() then
        prefix, count = "raid", GetNumGroupMembers()
    end
    for i = 1, lib and count or 0 do
        local unit = prefix .. i
        if UnitExists(unit) and not ns.Plain(UnitIsUnit(unit, "player")) then
            local wx, wy, where = lib:GetUnitWorldPosition(unit)
            wx, wy, where = ns.Plain(wx), ns.Plain(wy), ns.Plain(where)
            if type(wx) == "number" and type(wy) == "number" and where == instance then
                members[#members + 1] = { wx = wx, wy = wy, instance = instance }
            end
        end
    end
    return members
end

--- Paused there is no way to show, except back to the own corpse.
---@param surface GFSurface
---@return boolean
local function isWanted(surface)
    return Settings.Get(surface.name .. "Route") and (Trip.corpse ~= nil or not ns.StepWindow.isSmall) and #Trip.stops > 0
end

---@param elapsed number|nil
function Overlay.DrawMinimap(elapsed)
    if not minimap then
        return
    end
    local player = isWanted(minimap) and Trip.PlayerPoint()
    if not player then
        clear(minimap)
        return
    end
    minimap.isTurning = GetCVar("rotateMinimap") == "1"
    local facing = minimap.isTurning and ns.Plain(GetPlayerFacing()) or 0
    local yards, width = viewRadius(), Minimap:GetWidth() / 2
    local shape = GetMinimapShape and GetMinimapShape() or "ROUND"
    local scale = width / yards
    local sine, cosine = math.sin(facing), math.cos(facing)
    local state = ("%d|%d|%s|%.0f|%.1f|%.1f|%s"):format(
        Trip.revision, Settings.revision, tostring(player.instance), facing * STEPS_PER_RADIAN, yards, width, shape)
    local members = membersOf(player.instance)
    for _, member in ipairs(members) do
        state = ("%s|%.0f|%.0f"):format(state, member.wx * scale, member.wy * scale)
    end
    local drawnAt = minimap.drawnAt or player
    -- World x grows to the west, world y to the north.
    local east, north = (drawnAt.wx - player.wx) * -scale, (drawnAt.wy - player.wy) * scale
    local hasMoved = state ~= minimap.state or east * east + north * north > PUSH_PIXELS * PUSH_PIXELS
    if hasMoved then
        east, north = 0, 0
    end
    if minimap.east ~= east or minimap.north ~= north then
        minimap.east, minimap.north = east, north
        minimap.frame:SetPoint("CENTER", minimap.frame:GetParent(), "CENTER",
            east * cosine + north * sine, north * cosine - east * sine)
    end
    if hasMoved then
        minimap.state, minimap.drawnAt = state, player
        minimap.look = Painter.Look("minimap")
        local radius = width * MINIMAP_EDGE
        minimap.face = { radius = radius, halfHeight = shape == "SQUARE" and radius or nil }
        ---@param point GFPathPoint
        ---@return number|nil x
        ---@return number|nil y
        local function place(point)
            if point.instance ~= player.instance or not point.wx then
                return nil, nil
            end
            local right, up = (player.wx - point.wx) * scale, (point.wy - player.wy) * scale
            return right * cosine + up * sine, up * cosine - right * sine
        end
        local holes = { { x = 0, y = 0, radius = FREE_RADIUS } }
        for _, member in ipairs(members) do
            local x, y = place(member)
            holes[#holes + 1] = { x = x, y = y, radius = MEMBER_RADIUS }
        end
        minimap.face.holes = holes
        layOut(minimap, MINIMAP_REACH, place, isActive)
        -- The way was measured a moment ago, the line still starts right at the character.
        local first = minimap.paths[1]
        if minimap.count > 0 and first.isFromPlayer and first.n > 1 then
            first.xs[1], first.ys[1] = 0, 0
        end
        minimap.painter:DrawLines(minimap.paths, minimap.count, minimap.look, minimap.face)
        placeSigns(minimap, place)
    end
    animate(minimap, elapsed or 0, hasMoved)
end

---@type GFSurface|nil
local world

---@return number
local function worldLevel()
    local manager = WorldMapFrame.GetPinFrameLevelsManager and WorldMapFrame:GetPinFrameLevelsManager()
    return manager and manager:GetFrameLevelStart(WORLD_LEVEL_TYPE) or WORLD_LEVEL
end

---@return boolean
local function isAnyLeg()
    return true
end

---@param elapsed number|nil
function Overlay.DrawWorldMap(elapsed)
    if not world or not WorldMapFrame:IsShown() then
        return
    end
    local map = WorldMapFrame:GetMapID()
    local canvas = world.frame:GetParent()
    local width, height = canvas:GetWidth(), canvas:GetHeight()
    local zoom = WorldMapFrame:GetCanvasScale() or 1
    if not isWanted(world) or not map or width <= 0 or zoom <= 0 then
        clear(world)
        return
    end
    local state = ("%d|%d|%d|%.3f|%.0f"):format(Trip.revision, Settings.revision, map, zoom, width)
    local hasMoved = state ~= world.state
    if hasMoved then
        world.state = state
        world.look = Painter.Look("world")
        world.frame:SetFrameLevel(worldLevel()) -- other addons may shift the game's levels
        -- The canvas grows when zooming in. Undone here, so lines and signs keep their size.
        world.frame:SetScale(1 / zoom)
        width, height = width * zoom, height * zoom
        world.face = { radius = width / 2, halfHeight = height / 2 }
        ---@param point GFPathPoint
        ---@return number|nil x
        ---@return number|nil y
        local function place(point)
            local x, y = Geo.Project(point, map)
            if not (x and y) then
                return nil, nil
            end
            return (x - 0.5) * width, (0.5 - y) * height
        end
        layOut(world, WORLD_REACH, place, isAnyLeg)
        world.painter:DrawLines(world.paths, world.count, world.look, world.face)
        placeSigns(world, place)
    end
    animate(world, elapsed or 0, hasMoved)
end

--- Called once at login, when both maps exist.
function Overlay.Create()
    if Minimap and not minimap then
        minimap = newSurface("minimap", Minimap, 1)
        minimap.frame:ClearAllPoints() -- it is pushed along, see above
        minimap.frame:SetSize(1, 1)
        minimap.frame:SetPoint("CENTER")
        local waited = 0
        minimap.frame:SetScript("OnUpdate", function(_, elapsed)
            waited = waited + elapsed
            if waited >= (minimap.isTurning and TURN_SECONDS or FRAME_SECONDS) then
                Overlay.DrawMinimap(waited)
                waited = 0
            end
        end)
    end
    local canvas = WorldMapFrame and WorldMapFrame.ScrollContainer and WorldMapFrame.ScrollContainer.Child
    if canvas and not world then
        world = newSurface("world", canvas, 20)
        world.frame:SetScript("OnUpdate", function(_, elapsed) Overlay.DrawWorldMap(elapsed) end)
    end
end
