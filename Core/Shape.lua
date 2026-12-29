local _, ns = ...

-- Pure logic: turns the corners of a path into curves and gives flights a gentle bow.
---@class GFShape
local Shape = {}
ns.Shape = Shape

local STRAIGHT = 0.08
local RADIANS_PER_STEP, MAX_STEPS = 0.3, 8
local BOW, BOW_STEPS = 0.14, 20

---@return table  forgets entries whose key is gone
local function weak()
    return setmetatable({}, { __mode = "k" })
end

---@type table<number, table<GFPathPoint[], GFPathPoint[]>>
local rounded = {}
---@type table<GFPathPoint, { from: GFPathPoint, points: GFPathPoint[] }>
local bows = weak()

---@param a GFPathPoint
---@param b GFPathPoint
---@param c GFPathPoint
---@param t number  0..1
---@return GFPathPoint
local function curve(a, b, c, t)
    local u = 1 - t
    return {
        wx = u * u * a.wx + 2 * u * t * b.wx + t * t * c.wx,
        wy = u * u * a.wy + 2 * u * t * b.wy + t * t * c.wy,
        instance = b.instance, at = t,
    }
end

---@param from GFPathPoint
---@param to GFPathPoint
---@param share number
---@return GFPathPoint
local function toward(from, to, share)
    return {
        wx = from.wx + (to.wx - from.wx) * share, wy = from.wy + (to.wy - from.wy) * share,
        instance = from.instance,
    }
end

--- The same path with round corners. Start and end stay.
---@param points GFPathPoint[]
---@param reach number  yards before and after a corner that the curve may use
---@return GFPathPoint[]
function Shape.Round(points, reach)
    rounded[reach] = rounded[reach] or weak()
    local known = rounded[reach][points]
    if known then
        return known
    end
    ---@type GFPathPoint[]
    local result = { points[1] }
    for i = 2, #points - 1 do
        local a, b, c = points[i - 1], points[i], points[i + 1]
        local inX, inY, outX, outY = b.wx - a.wx, b.wy - a.wy, c.wx - b.wx, c.wy - b.wy
        local before, after = math.sqrt(inX * inX + inY * inY), math.sqrt(outX * outX + outY * outY)
        local cut = math.min(reach, before / 2, after / 2)
        local turn = before > 0 and after > 0
            and math.acos(math.max(-1, math.min(1, (inX * outX + inY * outY) / (before * after)))) or 0
        if cut < 0.5 or turn < STRAIGHT then
            result[#result + 1] = b
        else
            local first, last = toward(b, a, cut / before), toward(b, c, cut / after)
            local steps = math.max(2, math.min(MAX_STEPS, math.ceil(turn / RADIANS_PER_STEP)))
            for step = 0, steps do
                result[#result + 1] = curve(first, b, last, step / steps)
            end
        end
    end
    if #points > 1 then
        result[#result + 1] = points[#points]
    end
    rounded[reach][points] = result
    return result
end

--- A gentle bow between two places, for flights and ships.
---@param from GFPathPoint|GFNode
---@param to GFPathPoint|GFNode
---@return GFPathPoint[]
function Shape.Bow(from, to)
    local known = bows[to]
    if known and known.from == from then
        return known.points
    end
    local dx, dy = to.wx - from.wx, to.wy - from.wy
    local middle = {
        wx = from.wx + dx / 2 - dy * BOW * 2, wy = from.wy + dy / 2 + dx * BOW * 2, instance = from.instance,
    }
    ---@type GFPathPoint[]
    local points = {}
    for step = 0, BOW_STEPS do
        points[step + 1] = curve(from, middle, to, step / BOW_STEPS)
    end
    bows[to] = { from = from, points = points }
    return points
end

--- Place on the bow after a share of the way.
---@param from GFPathPoint|GFNode
---@param to GFPathPoint|GFNode
---@param share number  0..1
---@return GFPathPoint
function Shape.PointOnBow(from, to, share)
    local points = Shape.Bow(from, to)
    local place = share * BOW_STEPS
    local index = math.min(BOW_STEPS - 1, math.floor(place))
    return toward(points[index + 1], points[index + 2], place - index)
end
