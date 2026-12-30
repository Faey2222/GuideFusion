local _, ns = ...

local Theme, Geo, Journey, Shape = ns.Theme, ns.Geo, ns.Journey, ns.Shape

-- Own map view instead of Blizzard's world map: no taint, no interference.
---@class GFMapCanvas
---@field frame Frame|table
---@field journey GFJourney|nil
---@field view "zone"|"continent"|"world"
---@field mask Texture|table|nil  shape of a picture
---@field onNodeClick fun(index: number)|nil
---@field onNodeMenu fun(nodes: GFNode[])|nil  right click on a pin
---@field onZoom fun(step: 1|-1)|nil
---@field onPlace fun(map: number, x: number, y: number)|nil  Shift and click on the map
---@field menuHint string|nil  last line of a pin's tooltip
local Canvas = {}
Canvas.__index = Canvas
ns.MapCanvas = Canvas

local ASPECT = 1002 / 668
-- Points closer than this are merged into one line, which keeps large journeys cheap.
local MIN_LINE_PIXELS = 4
local MAX_LINES = 4000
-- Lines: a coloured core over a soft shadow. Travel and unknown ways are dashed.
-- The core has soft edges, which take part of its width.
local WALK_WIDTH, TRAVEL_WIDTH, SHADOW_WIDTH = 5, 3.8, 5
local DASH, DASH_GAP = 7, 5
local PREVIEW_STROKE = 0.62
-- Yards before and after a corner that may be rounded.
local CORNER_REACH = 30
-- Ways that do not lead to or from the marked point step back.
local DIM_ALPHA, BRIGHT_ALPHA = 0.28, 1
local MAX_PINS = 400
local PIN_SIZE, DUNGEON_PIN_SIZE, FOCUS_SCALE = 18, 24, 1.35
-- Closer pins become one that lists everything there.
local PIN_MERGE_PIXELS = 15
local PASSED_ALPHA = 0.4
-- While one point is marked, the others step back until the mouse is over them.
local ASIDE_ALPHA, PASSED_ASIDE_ALPHA = 0.45, 0.25
local MAX_TOOLTIP_NODES = 8
---@type table<GFNodeKind, number>  the most important sign of a merged pin wins
local PIN_RANK = { path = 0, travel = 1, complete = 2, accept = 3, turnin = 4, dungeon = 5 }
-- Slightly darkened map, so the route stands out.
local ART_SHADE = { 0.78, 0.78, 0.82 }
local SMALLEST_TEXTURE = 16
local PLAYER_SECONDS = 0.1

--- Lays a line between the ends of a stroke.
---@param entry table
---@param line table
---@param file string
---@param isSoft boolean  translucent pieces of a way fade into each other
local function place(entry, line, file, isSoft)
    local x1, y1, x2, y2 = entry.x1, entry.y1, entry.x2, entry.y2
    if isSoft then
        x1, y1, x2, y2 = ns.RoutePainter.Soften(line, file, x1, y1, x2, y2)
    else
        if line.fade then
            line.fade = nil
            line:SetTexture(Theme.Media(file))
        end
        if entry.isWay then
            -- Pieces of a full line overlap a little, so no bend shows a gap.
            local grow = 0.5 / math.max(0.5, math.sqrt((x2 - x1) ^ 2 + (y2 - y1) ^ 2))
            local dx, dy = (x2 - x1) * grow, (y2 - y1) * grow
            x1, y1, x2, y2 = x1 - dx, y1 - dy, x2 + dx, y2 + dy
        end
    end
    line:SetStartPoint("TOPLEFT", entry.frame, x1, -y1)
    line:SetEndPoint("TOPLEFT", entry.frame, x2, -y2)
end

---@param entry table
---@param isLit boolean
local function paintLine(entry, isLit)
    entry.isLit = isLit
    -- Where ways cross, the bright one lies above.
    entry.line:SetDrawLayer("ARTWORK", isLit and 1 or 0)
    entry.shadow:SetDrawLayer("BORDER", isLit and 1 or 0)
    place(entry, entry.shadow, "line-shadow", entry.isWay)
    place(entry, entry.line, "line-core", entry.isWay and not isLit)
    local alpha = isLit and BRIGHT_ALPHA or DIM_ALPHA
    local color, shade = Theme.LegColor(entry.mode), Theme.colors.shade
    entry.line:SetVertexColor(color[1], color[2], color[3], alpha)
    entry.shadow:SetVertexColor(shade[1], shade[2], shade[3], alpha)
end

---@param parent Frame|table
---@param width number
---@return GFMapCanvas
function Canvas.New(parent, width)
    local self = setmetatable({}, Canvas)
    self.width, self.height = width, width / ASPECT
    self.view = "zone"
    self.tiles, self.overlays, self.pins, self.pinCount = {}, {}, {}, 0
    self.drawn, self.drawnCount = {}, 0
    self.playerAge = 0

    local frame = CreateFrame("Frame", nil, parent, "BackdropTemplate")
    frame:SetSize(self.width, self.height)
    frame:SetClipsChildren(true)
    Theme.Panel(frame, Theme.colors.panel)
    self.frame = frame
    ns.Placement.Forward(frame)
    frame:EnableMouseWheel(true)
    frame:SetScript("OnMouseWheel", function(_, delta)
        if not ns.Placement.OnWheel(delta) and self.onZoom then
            self.onZoom(delta > 0 and 1 or -1)
        end
    end)
    frame:SetScript("OnMouseUp", function(_, button)
        if button == "RightButton" and self.onZoom then
            self.onZoom(-1)
        elseif button == "LeftButton" and IsShiftKeyDown() then
            self:PlaceTarget()
        end
    end)
    frame:SetScript("OnUpdate", function(_, elapsed)
        self.playerAge = self.playerAge + elapsed
        if self.lineColor ~= ns.Settings.Get("lineColor") then
            self:Recolor()
        end
        if self.playerAge >= PLAYER_SECONDS then
            self:UpdatePlayer()
        end
    end)

    self.art = CreateFrame("Frame", nil, frame)
    self.art:SetAllPoints()
    self.routes = CreateFrame("Frame", nil, frame)
    self.routes:SetAllPoints()
    self.routes:SetFrameLevel(frame:GetFrameLevel() + 5)
    self.points = CreateFrame("Frame", nil, frame)
    self.points:SetAllPoints()
    self.points:SetFrameLevel(frame:GetFrameLevel() + 10)

    local top = CreateFrame("Frame", nil, frame)
    top:SetAllPoints()
    top:SetFrameLevel(frame:GetFrameLevel() + 20)
    -- The dot is the playback position, the arrow the character.
    self.halo = Theme.Texture(top, "BACKGROUND", Theme.Media("disc"), Theme.colors.shade)
    self.halo:SetSize(16, 16)
    self.marker = Theme.Texture(top, "BORDER", Theme.Media("disc"), Theme.colors.accent)
    self.marker:SetSize(11, 11)
    self.playerHalo = Theme.Texture(top, "ARTWORK", Theme.Media("traveller-halo"), Theme.colors.shade)
    self.playerHalo:SetSize(34, 34)
    self.player = Theme.Texture(top, "OVERLAY", Theme.Media("traveller"), Theme.colors.bright)
    self.player:SetSize(22, 22)
    self.player:Hide()
    self.playerHalo:Hide()

    self.flag = Theme.Medal(top)
    self.flag:Hide()

    self.message = Theme.Text(top, "title", Theme.colors.text)
    self.message:SetPoint("CENTER")
    self.note = Theme.Text(top, "small", Theme.colors.text)
    self.note:SetPoint("BOTTOMLEFT", 10, 8)
    self.note:SetShadowColor(0, 0, 0, 1)
    self.note:SetShadowOffset(1, -1)
    self:HideMarker()
    return self
end

--- The player picked another colour for the route.
function Canvas:Recolor()
    self.lineColor = ns.Settings.Get("lineColor")
    for i = 1, self.drawnCount do
        paintLine(self.drawn[i], self.drawn[i].isLit)
    end
end

function Canvas:HideMarker()
    self.marker:Hide()
    self.halo:Hide()
end

--- Hands over the place under the mouse.
function Canvas:PlaceTarget()
    if not (self.map and self.onPlace) or self.view == "world" then
        return
    end
    local cursorX, cursorY = GetCursorPosition()
    local scale = self.frame:GetEffectiveScale()
    local x = (cursorX / scale - self.frame:GetLeft()) / self.width
    local y = (self.frame:GetTop() - cursorY / scale) / self.height
    if x >= 0 and x <= 1 and y >= 0 and y <= 1 then
        self.onPlace(self.map, x, y)
    end
end

--- Shows the place the player picked, if it is on this map.
function Canvas:UpdateFlag()
    local target = self.journey and self.map and ns.Trip.target
    local x, y
    if target then
        x, y = self:ToPixels(target)
    end
    local isVisible = x ~= nil and self:IsInside(x, y)
    self.flag:SetShown(isVisible)
    if isVisible then
        local icon, color = Theme.Sign(target)
        self.flag:SetSign(PIN_SIZE * FOCUS_SCALE, icon, color, Theme.colors.bright)
        self.flag:ClearAllPoints()
        self.flag:SetPoint("CENTER", self.frame, "TOPLEFT", x, -y)
    end
end

--- Shows the character, if it is on this map.
function Canvas:UpdatePlayer()
    self.playerAge = 0
    self:UpdateFlag()
    local point = self.journey and self.map and ns.Trip.PlayerPoint()
    local x, y
    if point then
        x, y = self:ToPixels(point)
    end
    local isVisible = x ~= nil and self:IsInside(x, y)
    self.player:SetShown(isVisible)
    self.playerHalo:SetShown(isVisible)
    if not isVisible then
        return
    end
    local facing = ns.Plain(GetPlayerFacing()) or 0
    for _, texture in ipairs({ self.playerHalo, self.player }) do
        texture:ClearAllPoints()
        texture:SetPoint("CENTER", self.frame, "TOPLEFT", x, -y)
        texture:SetRotation(facing)
    end
end

---@param text string|nil
function Canvas:SetMessage(text)
    self.message:SetText(text or "")
end

--- Small line at the lower edge of the map.
---@param text string
function Canvas:SetNote(text)
    self.note:SetText(text)
end

---@param map number
function Canvas:DrawArt(map)
    if self.artMap == map then
        return
    end
    self.artMap = map
    for _, textures in ipairs({ self.tiles, self.overlays }) do
        for _, texture in ipairs(textures) do
            texture:Hide()
        end
    end
    local layers = C_Map.GetMapArtLayers(map)
    local layer = layers and layers[1]
    local textures = layer and C_Map.GetMapArtLayerTextures(map, 1)
    if not textures then
        return
    end
    local columns = math.ceil(layer.layerWidth / layer.tileWidth)
    local scaleX, scaleY = self.width / layer.layerWidth, self.height / layer.layerHeight
    for i, file in ipairs(textures) do
        local tile = self.tiles[i]
        if not tile then
            tile = self.art:CreateTexture(nil, "BACKGROUND")
            self.tiles[i] = tile
            self:Cut(tile)
        end
        local column, row = (i - 1) % columns, math.floor((i - 1) / columns)
        tile:SetTexture(file)
        tile:SetSize(layer.tileWidth * scaleX, layer.tileHeight * scaleY)
        tile:ClearAllPoints()
        tile:SetPoint("TOPLEFT", column * layer.tileWidth * scaleX, -row * layer.tileHeight * scaleY)
        tile:SetVertexColor(unpack(ART_SHADE))
        tile:Show()
    end
    self:DrawOverlays(map, layer, scaleX, scaleY)
end

--- Small map with the whole way of a journey through one zone, only to look at.
---@param parent Frame|table
---@param width number
---@return GFMapCanvas
function Canvas.NewPreview(parent, width)
    local self = Canvas.New(parent, width)
    self.isPreview = true
    self.frame:EnableMouse(false)
    self.frame:EnableMouseWheel(false)
    self.frame:SetScript("OnUpdate", nil)
    return self
end

--- Shows the zone in which most of the journey happens.
---@param journey GFJourney
function Canvas:Preview(journey)
    ---@type table<number, number>, number|nil
    local counts, best = {}, nil
    for _, node in ipairs(journey.nodes) do
        counts[node.map] = (counts[node.map] or 0) + (node.kind == "path" and 0 or 1)
        if not best or counts[node.map] > counts[best] then
            best = node.map
        end
    end
    local isOtherMap = best ~= self.map
    self.journey, self.map, self.lineColor = journey, best, ns.Settings.Get("lineColor")
    if isOtherMap then
        self:DrawArt(best)
    end
    self:DrawRoute(nil)
    for i = 1, self.drawnCount do
        paintLine(self.drawn[i], true)
    end
end

--- Only the picture of a map, without anything on it.
---@param parent Frame|table
---@param width number
---@param height number
---@return GFMapCanvas  with the frame `art`
function Canvas.NewPicture(parent, width, height)
    local self = setmetatable({ width = width, height = height, tiles = {}, overlays = {} }, Canvas)
    self.art = CreateFrame("Frame", nil, parent)
    self.art:SetSize(width, height)
    return self
end

--- Gives a part of the map the shape of the picture, if it has one.
---@param texture Texture|table
function Canvas:Cut(texture)
    if self.mask then
        texture:AddMaskTexture(self.mask)
    end
end

--- Visible part of a texture tile. Files are padded to powers of two.
---@param total number  size of the whole picture
---@param index number  tile index, from 0
---@param tileSize number
---@return number shown
---@return number share  0..1 of the file
local function tilePart(total, index, tileSize)
    local shown = math.min(tileSize, total - index * tileSize)
    local file = SMALLEST_TEXTURE
    while file < shown do
        file = file * 2
    end
    return shown, shown / file
end

--- Draws every part of the zone as explored, no matter what the character has seen.
---@param map number
---@param layer table
---@param scaleX number
---@param scaleY number
function Canvas:DrawOverlays(map, layer, scaleX, scaleY)
    local used = 0
    for _, overlay in ipairs(ns.MapOverlays[map] or {}) do
        local left, top, width, height = overlay[1], overlay[2], overlay[3], overlay[4]
        local columns = math.ceil(width / layer.tileWidth)
        for i = 5, #overlay do
            local column, row = (i - 5) % columns, math.floor((i - 5) / columns)
            local shownWidth, shareX = tilePart(width, column, layer.tileWidth)
            local shownHeight, shareY = tilePart(height, row, layer.tileHeight)
            used = used + 1
            local texture = self.overlays[used]
            if not texture then
                texture = self.art:CreateTexture(nil, "ARTWORK")
                self.overlays[used] = texture
                self:Cut(texture)
            end
            texture:SetTexture(overlay[i])
            texture:SetTexCoord(0, shareX, 0, shareY)
            texture:SetSize(shownWidth * scaleX, shownHeight * scaleY)
            texture:ClearAllPoints()
            texture:SetPoint("TOPLEFT", (left + column * layer.tileWidth) * scaleX,
                -(top + row * layer.tileHeight) * scaleY)
            texture:SetVertexColor(unpack(ART_SHADE))
            texture:Show()
        end
    end
end

---@param node GFNode|GFPathPoint
---@return number|nil px
---@return number|nil py
function Canvas:ToPixels(node)
    local x, y = Geo.Project(node, self.map)
    if not (x and y) then
        return nil, nil
    end
    return x * self.width, y * self.height
end

---@param px number
---@param py number
---@return boolean
function Canvas:IsInside(px, py)
    return px >= 0 and py >= 0 and px <= self.width and py <= self.height
end

---@param node GFNode
---@param index number
---@param x1 number
---@param y1 number
---@param x2 number
---@param y2 number
function Canvas:AddStroke(node, index, x1, y1, x2, y2)
    if self.drawnCount >= MAX_LINES then
        return
    end
    self.drawnCount = self.drawnCount + 1
    local entry = self.drawn[self.drawnCount]
    if not entry then
        entry = {
            frame = self.routes,
            shadow = self.routes:CreateLine(nil, "BORDER"),
            line = self.routes:CreateLine(nil, "ARTWORK"),
        }
        entry.shadow:SetTexture(Theme.Media("line-shadow"))
        entry.line:SetTexture(Theme.Media("line-core"))
        self.drawn[self.drawnCount] = entry
    end
    entry.index, entry.mode = index, node.mode
    entry.x1, entry.y1, entry.x2, entry.y2 = x1, y1, x2, y2
    entry.isWay = node.mode == "walk" and node.path ~= nil
    local width = (entry.isWay and WALK_WIDTH or TRAVEL_WIDTH) * (self.isPreview and PREVIEW_STROKE or 1)
    entry.line:SetThickness(width)
    entry.shadow:SetThickness(width + SHADOW_WIDTH)
    entry.shadow:Show()
    entry.line:Show()
    paintLine(entry, false)
end

---@param node GFNode
---@param index number
---@param x1 number
---@param y1 number
---@param x2 number
---@param y2 number
function Canvas:AddLine(node, index, x1, y1, x2, y2)
    if node.mode == "walk" and node.path then
        self:AddStroke(node, index, x1, y1, x2, y2)
        return
    end
    local length = math.sqrt((x2 - x1) ^ 2 + (y2 - y1) ^ 2)
    local stepX, stepY = (x2 - x1) / length, (y2 - y1) / length
    if self.dashIndex ~= index then
        self.dashIndex, self.dashed = index, 0
    end
    -- Dashes go on evenly over the pieces of a bow.
    for start = -(self.dashed % (DASH + DASH_GAP)), length, DASH + DASH_GAP do
        local from, stop = math.max(0, start), math.min(length, start + DASH)
        local fromX, fromY = x1 + stepX * from, y1 + stepY * from
        if stop > from and self:IsInside(fromX, fromY) then
            self:AddStroke(node, index, fromX, fromY, x1 + stepX * stop, y1 + stepY * stop)
        end
    end
    self.dashed = self.dashed + length
end

--- Continues the route; steps too short to see are merged into the next one.
---@param node GFNode
---@param index number
---@param lastX number|nil
---@param lastY number|nil
---@param px number
---@param py number
---@return number lastX
---@return number lastY
function Canvas:LineTo(node, index, lastX, lastY, px, py)
    if not (lastX and lastY) then
        return px, py
    end
    local dx, dy = px - lastX, py - lastY
    if dx * dx + dy * dy < MIN_LINE_PIXELS * MIN_LINE_PIXELS then
        return lastX, lastY
    end
    if self:IsInside(px, py) or self:IsInside(lastX, lastY) then
        self:AddLine(node, index, lastX, lastY, px, py)
    end
    return px, py
end

--- Everything there is to do at a pin.
---@param canvas GFMapCanvas
---@param pin Button|table
local function showPinTooltip(canvas, pin)
    ns.Tip:SetOwner(pin, "ANCHOR_RIGHT")
    for i, node in ipairs(pin.nodes) do
        if i > MAX_TOOLTIP_NODES then
            ns.Tip:AddLine(ns.L.MORE:format(#pin.nodes - MAX_TOOLTIP_NODES), unpack(Theme.colors.muted, 1, 3))
            break
        end
        Theme.AddNodeLines(ns.Tip, node)
    end
    if canvas.menuHint then
        ns.Tip:AddLine(canvas.menuHint, unpack(Theme.colors.muted, 1, 3))
    end
    ns.Tip:Show()
end

---@param count number
---@return Button|table
function Canvas:GetPin(count)
    local pin = self.pins[count]
    if not pin then
        pin = Theme.Medal(self.points, "Button")
        pin:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        pin:SetScript("OnEnter", function()
            pin:SetAlpha(1)
            showPinTooltip(self, pin)
        end)
        pin:SetScript("OnLeave", function()
            pin:SetAlpha(pin.rest or 1)
            ns.Tip:Hide()
        end)
        pin:SetScript("OnClick", function(_, button)
            if button == "RightButton" then
                if self.onNodeMenu then
                    self.onNodeMenu(pin.nodes)
                end
            elseif self.onNodeClick then
                self.onNodeClick(pin.first)
            end
        end)
        self.pins[count] = pin
    end
    return pin
end

--- Adds a node to the pin at its place, or creates one.
---@param node GFNode
---@param index number
---@param px number
---@param py number
function Canvas:AddPin(node, index, px, py)
    for i = 1, self.pinCount do
        local pin = self.pins[i]
        local dx, dy = pin.x - px, pin.y - py
        if dx * dx + dy * dy < PIN_MERGE_PIXELS * PIN_MERGE_PIXELS then
            pin.nodes[#pin.nodes + 1] = node
            pin.last = index
            self.pinOf[index] = pin
            if PIN_RANK[node.kind] > PIN_RANK[pin.sign.kind] then
                pin.sign = node
            end
            return
        end
    end
    if self.pinCount >= MAX_PINS then
        return
    end
    self.pinCount = self.pinCount + 1
    local pin = self:GetPin(self.pinCount)
    pin.x, pin.y, pin.nodes, pin.sign, pin.first, pin.last = px, py, { node }, node, index, index
    self.pinOf[index] = pin
    pin:ClearAllPoints()
    pin:SetPoint("CENTER", self.points, "TOPLEFT", px, -py)
    pin:Show()
end

--- Highlights the pin of the current goal and fades all others, the ones behind the most.
---@param index number
---@param goal number|nil
function Canvas:PaintPins(index, goal)
    local focus = goal and self.pinOf[goal]
    for i = 1, self.pinCount do
        local pin = self.pins[i]
        local isDungeon = pin.sign.kind == "dungeon"
        local size = isDungeon and DUNGEON_PIN_SIZE or PIN_SIZE
        local shown = pin == focus and self.journey.nodes[goal] or pin.sign
        local icon, color = Theme.Sign(shown)
        if pin == focus then
            pin:SetSign(size * FOCUS_SCALE, icon, color, Theme.colors.bright)
            pin.rest = 1
        else
            local isPassed = pin.last <= index
            pin:SetSign(size, icon, color)
            pin.rest = focus and (isPassed and PASSED_ASIDE_ALPHA or ASIDE_ALPHA) or isPassed and PASSED_ALPHA or 1
        end
        pin:SetAlpha(pin.rest)
        pin:SetFrameLevel(self.points:GetFrameLevel() + (pin == focus and 3 or isDungeon and 2 or 1))
    end
end

--- Highlights the ways that lead to the marked point and on from it.
---@param index number
---@param goal number|nil
function Canvas:PaintWays(index, goal)
    local nodes = self.journey.nodes
    local first, last = 1, index
    if goal then
        local pin = self.pinOf[goal]
        --- Further things to do at the same place are no way.
        ---@param from number
        ---@param step number
        ---@return number
        local function neighbour(from, step)
            local i = from + step
            while nodes[i] and (nodes[i].kind == "path" or pin and self.pinOf[i] == pin) do
                i = i + step
            end
            return i
        end
        -- A line belongs to the node it leads to.
        first, last = neighbour(goal, -1) + 1, neighbour(goal, 1)
    end
    for i = 1, self.drawnCount do
        local entry = self.drawn[i]
        local isLit = entry.index >= first and entry.index <= last
        if isLit ~= entry.isLit then
            paintLine(entry, isLit)
        end
    end
end

--- Points between a node and the one before: the walking path or the bow of a flight.
---@param node GFNode
---@param before GFNode|nil
---@return GFPathPoint[]|nil
local function pointsTo(node, before)
    if node.path then
        return Shape.Round(node.path.points, CORNER_REACH)
    elseif before and node.mode ~= "walk" and node.wx and before.wx and node.instance == before.instance then
        return Shape.Bow(before, node)
    end
    return nil
end

--- Redraws route and nodes for the current map.
---@param chapter number|nil  only this chapter, nil for all
function Canvas:DrawRoute(chapter)
    for i = 1, self.drawnCount do
        self.drawn[i].line:Hide()
        self.drawn[i].shadow:Hide()
    end
    for _, pin in ipairs(self.pins) do
        pin:Hide()
    end
    self.drawnCount = 0
    self.pinCount, self.pinOf, self.pinsAt = 0, {}, nil
    self.dashIndex = nil

    local lastX, lastY
    for index, node in ipairs(self.journey.nodes) do
        if chapter and node.chapter ~= chapter then
            lastX, lastY = nil, nil
        else
            if lastX then
                for _, point in ipairs(pointsTo(node, self.journey.nodes[index - 1]) or {}) do
                    local pointX, pointY = self:ToPixels(point)
                    if pointX then
                        lastX, lastY = self:LineTo(node, index, lastX, lastY, pointX, pointY)
                    end
                end
            end
            local px, py = self:ToPixels(node)
            if not px then
                lastX, lastY = nil, nil
            else
                lastX, lastY = self:LineTo(node, index, lastX, lastY, px, py)
                local isDungeon = node.kind == "dungeon"
                if (isDungeon or self.view == "zone" and node.kind ~= "path" and not self.isPreview)
                    and self:IsInside(px, py) then
                    self:AddPin(node, index, px, py)
                end
            end
        end
    end
end

---@param nodeIndex number
---@return number map
function Canvas:MapFor(nodeIndex)
    local node = self.journey.nodes[nodeIndex]
    if self.view == "world" then
        return Geo.WorldMap()
    elseif self.view == "continent" then
        return Geo.ContinentOf(node.map) or node.map
    end
    -- Follow stations, not single nodes, so the map does not flicker at zone borders.
    local station = Journey.StationAt(self.journey, nodeIndex)
    return station and self.journey.stations[station].map or node.map
end

---@param journey GFJourney|nil
function Canvas:SetJourney(journey)
    self.journey = journey
    self.map, self.chapter = nil, nil
    if not journey then
        self:HideMarker()
        self:UpdatePlayer()
    end
end

---@param view "zone"|"continent"|"world"
function Canvas:SetView(view)
    self.view = view
    self.map, self.chapter = nil, nil
end

--- Forces a new drawing of the route, for example after paths were found.
function Canvas:Invalidate()
    self.map, self.chapter = nil, nil
end

--- Shows the journey at a playback position.
---@param index number
---@param fraction number
function Canvas:Update(index, fraction)
    local journey = self.journey
    local node = journey and journey.nodes[index]
    if not node then
        return
    end
    local map = self:MapFor(index)
    local chapter = self.view == "zone" and node.chapter or nil
    if map ~= self.map or chapter ~= self.chapter then
        self.map, self.chapter = map, chapter
        self:DrawArt(map)
        self:DrawRoute(chapter)
        self:UpdatePlayer()
    end

    local goal = Journey.GoalAt(journey, index, fraction)
    if self.pinsAt ~= index or self.pinsGoal ~= goal then
        self.pinsAt, self.pinsGoal = index, goal
        self:PaintPins(index, goal)
        self:PaintWays(index, goal)
    end

    local following = journey.nodes[index + 1]
    local x, y = self:ToPixels(node)
    local nextX, nextY
    if following and fraction > 0 then
        if following.path then
            x, y = self:ToPixels(Journey.PointAlong(following.path, fraction))
        elseif pointsTo(following, node) then
            x, y = self:ToPixels(Shape.PointOnBow(node, following, fraction))
        else
            nextX, nextY = self:ToPixels(following)
        end
    end
    if x and nextX then
        x, y = x + (nextX - x) * fraction, y + (nextY - y) * fraction
    end
    if not x then
        self:HideMarker()
        return
    end
    local focus = goal and self.pinOf[goal]
    if focus and (focus.x - x) ^ 2 + (focus.y - y) ^ 2 < PIN_SIZE * PIN_SIZE then
        self:HideMarker() -- it would cover the sign of the goal, which is highlighted anyway
        return
    end
    for _, texture in ipairs({ self.halo, self.marker }) do
        texture:ClearAllPoints()
        texture:SetPoint("CENTER", self.frame, "TOPLEFT", x, -y)
        texture:Show()
    end
end
