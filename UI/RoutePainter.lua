local _, ns = ...

local Theme, Settings = ns.Theme, ns.Settings

-- Draws routes on any frame: minimap, world map and the preview in the settings.
-- Coordinates are pixels around the frame's centre, x to the right and y up.
---@class GFRoutePainter
---@field frame Frame|table
local Painter = {}
Painter.__index = Painter
ns.RoutePainter = Painter

---@class GFPixelPath
---@field xs number[]
---@field ys number[]
---@field n number
---@field mode GFTravelMode
---@field isCurrent boolean
---@field isFromPlayer boolean|nil
---@field isForeign boolean|nil     along a guide of another addon
---@field isToCorpse boolean|nil

---@class GFRouteLook
---@field style "line"|"dots"|"sparkle"
---@field width number
---@field alpha number      0..1, everything
---@field later number      0..1, legs after the current one
---@field shadow number     0..1
---@field isFlowing boolean

--- The part of the frame that may be drawn on: a circle, or a box if halfHeight is set.
---@class GFFace
---@field radius number     or half the width
---@field halfHeight number|nil
---@field holes { x: number, y: number, radius: number }[]|nil  places that stay free

---@class GFPool
---@field items table[]
---@field used number
---@field shown number
---@field create fun(): table

-- The texture's soft edge takes part of the thickness.
local CORE_EDGE, SHADOW_EDGE, GLOW_SIZE = 1.35, 5, 3.6
local GLOW_ALPHA = 0.4
local OVERLAP = 0.5
local DASH, DASH_GAP, TRAVEL_WIDTH = 8, 6, 0.75
-- A light is made of soft dots that all lie on the line, so it follows every bend.
local GLINT_LENGTH, GLINT_PIECE, GLINT_SPACING, GLINT_ALPHA, GLINT_SIZE = 22, 2.75, 46, 0.8, 1.9
local GLINT_PIECES = GLINT_LENGTH / GLINT_PIECE
-- Translucent lines fade at their ends over this many pixels, into the next one.
local FADE_PIXELS, FADES = 3, { 33, 17, 9, 5, 3, 2 }
local DOT_SIZE, DOT_SPACING = 1.5, 3.1
local SPARK_SIZE, SPARK_SPACING, SPARK_RATE = 4.4, 3.4, 2.4
-- Spreads neighbours evenly over the cycle without a visible pattern.
local GOLDEN = 0.618034
local FLOW_SPEED = 20
local MAX_MARKS, MAX_PIECES = 300, 800
local SMALLEST_PIECE = 0.05

--- Part of a line inside a circle around the origin.
---@param x1 number
---@param y1 number
---@param x2 number
---@param y2 number
---@param radius number
---@return number|nil from  0..1
---@return number|nil to    0..1
function Painter.ClipToCircle(x1, y1, x2, y2, radius)
    local dx, dy = x2 - x1, y2 - y1
    local a = dx * dx + dy * dy
    if a == 0 then
        return nil, nil
    end
    local b, c = 2 * (x1 * dx + y1 * dy), x1 * x1 + y1 * y1 - radius * radius
    local root = b * b - 4 * a * c
    if root <= 0 then
        return nil, nil
    end
    root = math.sqrt(root)
    local from, to = math.max(0, (-b - root) / (2 * a)), math.min(1, (-b + root) / (2 * a))
    if from >= to then
        return nil, nil
    end
    return from, to
end

---@param start number
---@param change number
---@param half number
---@param from number
---@param to number
---@return number from
---@return number to    not above from: nothing is left
local function clipAxis(start, change, half, from, to)
    if change == 0 then
        return from, math.abs(start) > half and -1 or to
    end
    local a, b = (-half - start) / change, (half - start) / change
    return math.max(from, math.min(a, b)), math.min(to, math.max(a, b))
end

--- Part of a line inside a box around the origin.
---@param x1 number
---@param y1 number
---@param x2 number
---@param y2 number
---@param halfWidth number
---@param halfHeight number
---@return number|nil from
---@return number|nil to
function Painter.ClipToBox(x1, y1, x2, y2, halfWidth, halfHeight)
    local from, to = clipAxis(x1, x2 - x1, halfWidth, 0, 1)
    from, to = clipAxis(y1, y2 - y1, halfHeight, from, to)
    if from >= to then
        return nil, nil
    end
    return from, to
end

---@param face GFFace
---@param x number
---@param y number
---@return boolean
function Painter.IsOnFace(face, x, y)
    if face.halfHeight then
        return math.abs(x) <= face.radius and math.abs(y) <= face.halfHeight
    end
    return x * x + y * y <= face.radius * face.radius
end

--- Whether something may be drawn there without covering a character.
---@param face GFFace
---@param x number
---@param y number
---@return boolean
local function isFree(face, x, y)
    if not Painter.IsOnFace(face, x, y) then
        return false
    end
    for _, hole in ipairs(face.holes or {}) do
        if (x - hole.x) ^ 2 + (y - hole.y) ^ 2 < hole.radius * hole.radius then
            return false
        end
    end
    return true
end

--- How a surface shall look with the current settings.
---@param surface "minimap"|"world"|nil  nil: as set, without the surface's own size
---@return GFRouteLook
function Painter.Look(surface)
    local size = surface and Settings.Get(surface .. "Size") / 100 or 1
    if surface == "minimap" then
        size = size * 0.8 -- the minimap is small
    end
    return {
        style = Settings.Get("lineStyle"),
        width = Settings.Get("lineWidth") * size,
        alpha = surface and Settings.Get(surface .. "Alpha") / 100 or 1,
        later = Settings.Get("laterAlpha") / 100,
        shadow = Settings.Get("lineShadow") / 100,
        isFlowing = Settings.Get("flow"),
    }
end

--- Whether the look changes by itself and needs constant drawing.
---@param look GFRouteLook
---@return boolean
function Painter.IsMoving(look)
    return look.isFlowing or look.style == "sparkle"
end

---@param create fun(): table
---@return GFPool
local function newPool(create)
    return { items = {}, used = 0, shown = 0, create = create }
end

---@param pool GFPool
---@return table
local function take(pool)
    pool.used = pool.used + 1
    local item = pool.items[pool.used]
    if not item then
        item = pool.create()
        pool.items[pool.used] = item
    end
    if not item.isTaken then
        item.isTaken = true
        item:Show()
    end
    return item
end

--- Colours a line or mark. These are painted up to thirty times a second, and most of the
--- time nothing about them changes but the place.
---@param item table
---@param color GFColor
---@param alpha number
local function tint(item, color, alpha)
    local r, g, b = color[1], color[2], color[3]
    if item.r ~= r or item.g ~= g or item.b ~= b or item.a ~= alpha then
        item.r, item.g, item.b, item.a = r, g, b, alpha
        item:SetVertexColor(r, g, b, alpha)
    end
end

--- Hides what the last drawing no longer needed.
---@param pool GFPool
local function finish(pool)
    for i = pool.used + 1, pool.shown do
        pool.items[i].isTaken = false
        pool.items[i]:Hide()
    end
    pool.shown = pool.used
end

---@param frame Frame|table
---@return GFRoutePainter
function Painter.New(frame)
    ---@param layer string
    ---@param level number
    ---@param file string
    ---@param blend string|nil
    ---@return fun(): table
    local function line(layer, level, file, blend)
        return function()
            local item = frame:CreateLine(nil, layer, nil, level)
            item:SetTexture(Theme.Media(file))
            item:SetBlendMode(blend or "BLEND")
            return item
        end
    end
    ---@param level number
    ---@param file string
    ---@param blend string|nil
    ---@return fun(): table
    local function mark(level, file, blend)
        return function()
            local item = frame:CreateTexture(nil, "OVERLAY", nil, level)
            item:SetTexture(Theme.Media(file))
            item:SetBlendMode(blend or "BLEND")
            return item
        end
    end
    -- One pool for each place within a light: a piece then keeps its brightness while it moves.
    ---@type GFPool[]
    local glints = {}
    for i = 1, GLINT_PIECES do
        glints[i] = newPool(mark(0, "glow", "ADD"))
    end
    return setmetatable({
        frame = frame,
        glows = newPool(line("BACKGROUND", 0, "line-shadow")),
        shadows = newPool(line("BORDER", 0, "line-shadow")),
        later = newPool(line("ARTWORK", 0, "line-core")),
        cores = newPool(line("ARTWORK", 1, "line-core")),
        dashShadows = newPool(line("BACKGROUND", 0, "line-shadow")),
        dashes = newPool(line("ARTWORK", 1, "line-core")),
        glints = glints,
        rims = newPool(mark(1, "disc")),
        dots = newPool(mark(2, "disc")),
        halos = newPool(mark(3, "glow", "ADD")),
        sparks = newPool(mark(4, "spark", "ADD")),
    }, Painter)
end

---@param pool GFPool
---@param x1 number
---@param y1 number
---@param x2 number
---@param y2 number
---@param width number
---@param color GFColor
---@param alpha number
---@param file string|nil  for soft ends, see Painter.Soften
function Painter:Stroke(pool, x1, y1, x2, y2, width, color, alpha, file)
    local item = take(pool)
    if item.width ~= width then
        item.width = width
        item:SetThickness(width)
    end
    tint(item, color, alpha)
    if file then
        x1, y1, x2, y2 = Painter.Soften(item, file, x1, y1, x2, y2)
    end
    item:SetStartPoint("CENTER", self.frame, x1, y1)
    item:SetEndPoint("CENTER", self.frame, x2, y2)
end

--- Gives a line soft ends that reach into its neighbours. Without them every bend of a
--- translucent line shows a gap on the outer and a dark spot on the inner side.
---@param item table   the line
---@param file string  "line-shadow" or "line-core"
---@param x1 number
---@param y1 number
---@param x2 number
---@param y2 number
---@return number x1
---@return number y1
---@return number x2
---@return number y2
function Painter.Soften(item, file, x1, y1, x2, y2)
    local length = math.sqrt((x2 - x1) ^ 2 + (y2 - y1) ^ 2)
    local share = FADES[#FADES]
    for _, candidate in ipairs(FADES) do
        if length / (candidate - 1) >= FADE_PIXELS then
            share = candidate
            break
        end
    end
    if item.fade ~= share then
        item.fade = share
        item:SetTexture(Theme.Media(file .. "-" .. share))
    end
    -- Neighbours meet in the middle of the fading part.
    local grow = 0.5 / (share - 1)
    local dx, dy = (x2 - x1) * grow, (y2 - y1) * grow
    return x1 - dx, y1 - dy, x2 + dx, y2 + dy
end

---@param pool GFPool
---@param x number
---@param y number
---@param size number
---@param color GFColor
---@param alpha number
---@return table
function Painter:Mark(pool, x, y, size, color, alpha)
    local item = take(pool)
    if item.size ~= size then
        item.size = size
        item:SetSize(size, size)
    end
    tint(item, color, alpha)
    item:SetPoint("CENTER", self.frame, "CENTER", x, y)
    return item
end

--- Visits places in even distances. Counted from the goal, so they stand still on the
--- ground while the player walks. A growing phase moves them toward the goal.
---@param path GFPixelPath
---@param spacing number
---@param phase number  pixels
---@param visit fun(x: number, y: number, stepX: number, stepY: number, index: number)
local function eachAlong(path, spacing, phase, visit)
    local cycle = math.floor(phase / spacing)
    local at, walked, index = spacing - (phase - cycle * spacing), 0, -cycle
    for i = path.n, 2, -1 do
        local x, y = path.xs[i], path.ys[i]
        local dx, dy = path.xs[i - 1] - x, path.ys[i - 1] - y
        local length = math.sqrt(dx * dx + dy * dy)
        while length > 0 and at <= walked + length do
            local share = (at - walked) / length
            visit(x + dx * share, y + dy * share, -dx / length, -dy / length, index)
            at, index = at + spacing, index + 1
        end
        walked = walked + length
    end
end

--- Visits evenly spaced strokes, cut into pieces that each lie on one straight part of the
--- path. Counted from the goal like above.
---@param path GFPixelPath
---@param spacing number
---@param length number   of a stroke
---@param piece number    longest piece
---@param phase number    pixels
---@param visit fun(x1: number, y1: number, x2: number, y2: number, share: number)  share: 0..1 along the stroke
local function eachStroke(path, spacing, length, piece, phase, visit)
    local walked = 0
    for i = path.n, 2, -1 do
        local x, y = path.xs[i], path.ys[i]
        local dx, dy = path.xs[i - 1] - x, path.ys[i - 1] - y
        local part = math.sqrt(dx * dx + dy * dy)
        dx, dy = dx / part, dy / part
        local at = 0
        while at < part do
            local place = (walked + at + phase) % spacing
            if place >= length then
                at = at + spacing - place
            else
                local index = math.floor(place / piece + 0.001)
                local stop = at + math.max(0.01, math.min(length, (index + 1) * piece) - place)
                local to = math.min(stop, part)
                if to - at > SMALLEST_PIECE then
                    visit(x + dx * at, y + dy * at, x + dx * to, y + dy * to, (index + 0.5) * piece / length)
                end
                at = stop
            end
        end
        walked = walked + part
    end
end

--- One straight part of the way on foot.
---@param path GFPixelPath
---@param look GFRouteLook
---@param x1 number
---@param y1 number
---@param x2 number
---@param y2 number
function Painter:Part(path, look, x1, y1, x2, y2)
    local color, alpha = Theme.LegColor(path.mode, path.isForeign, path.isToCorpse), look.alpha * (path.isCurrent and 1 or look.later)
    if look.shadow > 0 then
        self:Stroke(self.shadows, x1, y1, x2, y2, look.width + SHADOW_EDGE, Theme.colors.shade, alpha * look.shadow, "line-shadow")
    end
    if path.isCurrent then
        self:Stroke(self.glows, x1, y1, x2, y2, look.width * GLOW_SIZE, color, alpha * GLOW_ALPHA, "line-shadow")
    end
    if not path.isCurrent then
        self:Stroke(self.later, x1, y1, x2, y2, look.width * CORE_EDGE, color, alpha, "line-core")
        return
    end
    -- The full line just overlaps, that cannot be seen.
    local length = math.sqrt((x2 - x1) ^ 2 + (y2 - y1) ^ 2)
    local grow = alpha == 1 and length > 0 and OVERLAP / length or 0
    local dx, dy = (x2 - x1) * grow, (y2 - y1) * grow
    self:Stroke(self.cores, x1 - dx, y1 - dy, x2 + dx, y2 + dy, look.width * CORE_EDGE, color, alpha)
end

---@param path GFPixelPath
---@param look GFRouteLook
---@param face GFFace
function Painter:Line(path, look, face)
    if path.mode ~= "walk" or look.style ~= "line" then
        return -- made of marks
    end
    for i = 2, path.n do
        local x1, y1, x2, y2 = path.xs[i - 1], path.ys[i - 1], path.xs[i], path.ys[i]
        local from, to
        if face.halfHeight then
            from, to = Painter.ClipToBox(x1, y1, x2, y2, face.radius, face.halfHeight)
        else
            from, to = Painter.ClipToCircle(x1, y1, x2, y2, face.radius)
        end
        if from and to then
            local dx, dy = x2 - x1, y2 - y1
            ---@param a number
            ---@param b number
            local function draw(a, b)
                if a < b then
                    self:Part(path, look, x1 + dx * a, y1 + dy * a, x1 + dx * b, y1 + dy * b)
                end
            end
            ---@type { [1]: number, [2]: number }[]
            local gaps = {}
            for _, hole in ipairs(face.holes or {}) do
                local start, stop = Painter.ClipToCircle(x1 - hole.x, y1 - hole.y, x2 - hole.x, y2 - hole.y, hole.radius)
                if start then
                    gaps[#gaps + 1] = { start, stop }
                end
            end
            table.sort(gaps, function(a, b) return a[1] < b[1] end)
            for _, gap in ipairs(gaps) do
                draw(from, math.min(to, gap[1]))
                from = math.max(from, gap[2])
            end
            draw(from, to)
        end
    end
end

--- Everything that stands still.
---@param paths GFPixelPath[]
---@param count number
---@param look GFRouteLook
---@param face GFFace
function Painter:DrawLines(paths, count, look, face)
    local pools = { self.shadows, self.glows, self.later, self.cores }
    for _, pool in ipairs(pools) do
        pool.used = 0
    end
    for i = 1, count do
        self:Line(paths[i], look, face)
    end
    for _, pool in ipairs(pools) do
        finish(pool)
    end
end

--- What moves: dashes of flights and ships, lights that run along the current leg, or the
--- dots and sparkles of the other styles.
---@param paths GFPixelPath[]
---@param count number
---@param look GFRouteLook
---@param face GFFace
---@param time number  seconds
function Painter:DrawMarks(paths, count, look, face, time)
    local pools = { self.dashShadows, self.dashes, self.rims, self.dots, self.halos, self.sparks, unpack(self.glints) }
    for _, pool in ipairs(pools) do
        pool.used = 0
    end
    local flow = look.isFlowing and time * FLOW_SPEED or 0
    local pieces = 0
    local width, bright, shade = look.width, Theme.colors.bright, Theme.colors.shade
    for i = 1, count do
        local path = paths[i]
        local color = Theme.LegColor(path.mode, path.isForeign, path.isToCorpse)
        local alpha = look.alpha * (path.isCurrent and 1 or look.later)
        local phase = path.isCurrent and flow or 0
        if path.mode ~= "walk" then
            local thickness = width * TRAVEL_WIDTH
            eachStroke(path, DASH + DASH_GAP, DASH, DASH, phase, function(x1, y1, x2, y2)
                if self.dashes.used < MAX_MARKS and isFree(face, (x1 + x2) / 2, (y1 + y2) / 2) then
                    self:Stroke(self.dashShadows, x1, y1, x2, y2, thickness + SHADOW_EDGE, shade, alpha * look.shadow)
                    self:Stroke(self.dashes, x1, y1, x2, y2, thickness * CORE_EDGE, color, alpha)
                end
            end)
        elseif look.style == "line" then
            if path.isCurrent and look.isFlowing then
                eachStroke(path, GLINT_SPACING, GLINT_LENGTH, GLINT_PIECE, phase * 1.6, function(x1, y1, x2, y2, share)
                    local x, y = (x1 + x2) / 2, (y1 + y2) / 2
                    if pieces < MAX_PIECES and isFree(face, x, y) then
                        pieces = pieces + 1
                        -- Pieces cut short by a bend give less light.
                        local part = math.sqrt((x2 - x1) ^ 2 + (y2 - y1) ^ 2) / GLINT_PIECE
                        local light = math.sin(share * math.pi) ^ 2 * part
                        self:Mark(self.glints[math.floor(share * GLINT_PIECES) + 1], x, y, width * GLINT_SIZE, bright, alpha * GLINT_ALPHA * light)
                    end
                end)
            end
        elseif look.style == "dots" then
            local size = width * DOT_SIZE
            eachAlong(path, width * DOT_SPACING, phase, function(x, y)
                if self.dots.used < MAX_MARKS and isFree(face, x, y) then
                    self:Mark(self.rims, x, y, size + 3, shade, alpha * look.shadow)
                    self:Mark(self.dots, x, y, size, color, alpha)
                end
            end)
        else
            eachAlong(path, width * SPARK_SPACING, phase * 0.6, function(x, y, _, _, index)
                if self.sparks.used < MAX_MARKS and isFree(face, x, y) then
                    local wave = 0.5 + 0.5 * math.sin(time * SPARK_RATE + index * GOLDEN * 2 * math.pi)
                    local size = width * SPARK_SIZE * (0.6 + 0.4 * wave)
                    self:Mark(self.halos, x, y, size * 1.1, color, alpha * (0.25 + 0.35 * wave))
                    self:Mark(self.sparks, x, y, size, color, alpha * (0.45 + 0.55 * wave))
                end
            end)
        end
    end
    for _, pool in ipairs(pools) do
        finish(pool)
    end
end
