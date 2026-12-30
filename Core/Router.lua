local _, ns = ...

-- Finds walking paths on GuideFusion's own maps (Maps/, layout in tools/build_maps.py).
-- A* over cells of about 8 yards, spread over many frames, then straightened.
-- World axes here: x north, y west, as UnitPosition reports them.
---@class GFRouter
local Router = {}
ns.Router = Router

local TILE_YARDS = 1600 / 3
local NODES_PER_TILE = 16384 -- node id = tile * this + node inside the tile
local GOAL = -1

local FRAME_MILLISECONDS = 4
local CHECK_INTERVAL = 40    -- search steps between two looks at the clock
local COMBAT_WAIT = 1        -- seconds
local MAX_CACHED_TILES = 120
local SNAP_CELLS = 6         -- how far a guide point may lie from walkable ground
local SNAP_PENALTY = 2       -- walking to the point itself is dearer than walking on
local WIDE_CELLS, WIDE_PENALTY = 6, 20 -- the same where nothing right beside the point can be reached
local SWIM_COST = 3
local ENEMY_COST = 6         -- a detour is worth this much to stay out of an enemy town
local OFFROAD_COST = 2       -- a yard beside the road counts as two
local TOWN_YARDS = 60        -- how far the people of a town look
local HEURISTIC_WEIGHT = 1.1 -- slightly greedy: far fewer steps, paths at most 10 % longer
local ROAD_WEIGHT = 1.5       -- open country costs more than the estimate says, so it may lean ahead
local MIN_STEPS, STEPS_PER_CELL, MAX_STEPS = 40000, 1500, 400000
local MAX_STRAIGHT_CELLS = 60
local FULL_ROAD = 32           -- half of a cell painted makes it a road
local ROAD_SLACK = 1           -- a straightened way may cut the corner of a road by about a cell

local DIAGONAL = math.sqrt(2)
local DX = { 1, -1, 0, 0, 1, 1, -1, -1 }
local DY = { 0, 0, 1, -1, 1, -1, 1, -1 }
local LENGTH = { 1, 1, 1, 1, DIAGONAL, DIAGONAL, DIAGONAL, DIAGONAL }

local byte, floor, abs, max, min, huge = string.byte, math.floor, math.abs, math.max, math.min, math.huge

---@type table<number, number[]>  directions set in a step mask
local DIRECTIONS = {}
for mask = 0, 255 do
    local list, rest = {}, mask
    for direction = 1, 8 do
        if rest % 2 == 1 then
            list[#list + 1] = direction
        end
        rest = floor(rest / 2)
    end
    DIRECTIONS[mask] = list
end

---@class GFWalkMap
---@field size number   cells per tile side
---@field nx number
---@field ny number
---@field x0 number
---@field y0 number
---@field tiles table<number, string>

---@class GFTile
---@field raw string
---@field surface number   offsets into raw
---@field toBase number
---@field toFloor number
---@field first table<number, number>   cell -> its first floor node
---@field cellOf table<number, number>  floor node -> cell
---@field links table<number, number[]> node -> dx, dy, layer, cost, dx, ...

---@type table<GFWalkMap, table<number, GFTile|false>>
local cache = {}
local cachedTiles = 0

---@param map GFWalkMap
---@param k number
---@return GFTile|false
local function decodeTile(map, k)
    local packed = map.tiles[k]
    if not packed then
        return false
    end
    local compressed = C_EncodingUtil.DecodeBase64(packed)
    local raw = compressed and C_EncodingUtil.DecompressString(compressed, Enum.CompressionMethod.Zlib)
    if not raw then
        return false
    end
    local cells = map.size * map.size
    local a, b, c, d = byte(raw, 1, 4)
    local floors, linkCount = a + b * 256, c + d * 256
    local count = cells + floors
    ---@type GFTile
    local tile = {
        raw = raw,
        surface = 5 + cells, toBase = 5 + cells + count, toFloor = 5 + cells + 2 * count,
        first = {}, cellOf = {}, links = {},
    }
    local node = cells
    local position = raw:find("[^%z]", 5)
    while position and position < 5 + cells do
        local cell = position - 5
        tile.first[cell] = node
        for _ = 1, byte(raw, position) do
            tile.cellOf[node] = cell
            node = node + 1
        end
        position = raw:find("[^%z]", position + 1)
    end
    position = 5 + cells + 3 * count
    for _ = 1, linkCount do
        local low, high, dx, dy, layer, cost = byte(raw, position, position + 5)
        local from = low + high * 256
        local list = tile.links[from]
        if not list then
            list = {}
            tile.links[from] = list
        end
        local n = #list
        list[n + 1], list[n + 2], list[n + 3], list[n + 4] = dx - 128, dy - 128, layer, cost
        position = position + 6
    end
    return tile
end

---@param map GFWalkMap
---@param k number
---@return GFTile|false
local function getTile(map, k)
    local tiles = cache[map]
    if not tiles then
        tiles = {}
        cache[map] = tiles
    end
    local tile = tiles[k]
    if tile == nil then
        tile = decodeTile(map, k)
        tiles[k] = tile
        cachedTiles = cachedTiles + 1
    end
    return tile
end

--- Node on a layer of a global cell: layer 0 is the base surface, i the i-th extra floor.
---@param map GFWalkMap
---@param gx number
---@param gy number
---@param layer number
---@return number|nil id
---@return number|nil surface
local function nodeAt(map, gx, gy, layer)
    local size = map.size
    if gx < 0 or gy < 0 or gx >= map.nx * size or gy >= map.ny * size then
        return nil, nil
    end
    local k = floor(gx / size) * map.ny + floor(gy / size)
    local tile = getTile(map, k)
    if not tile then
        return nil, nil
    end
    local cell = (gx % size) * size + gy % size
    local node = cell
    if layer > 0 then
        local first = tile.first[cell]
        node = first and first + layer - 1
        if not node or tile.cellOf[node] ~= cell then
            return nil, nil
        end
    end
    local surface = byte(tile.raw, tile.surface + node)
    if surface == 0 then
        return nil, nil
    end
    return k * NODES_PER_TILE + node, surface
end

---@param map GFWalkMap
---@param id number
---@return number gx
---@return number gy
---@return GFTile tile
---@return number node
local function locate(map, id)
    local size = map.size
    local k = floor(id / NODES_PER_TILE)
    local node = id - k * NODES_PER_TILE
    local tile = getTile(map, k) --[[@as GFTile]]
    local cell = node < size * size and node or tile.cellOf[node]
    return floor(k / map.ny) * size + floor(cell / size), (k % map.ny) * size + cell % size, tile, node
end

--- All surfaces near a point: those of the closest cells with ground and one ring more,
--- so a point beside a wall or on a pedestal still finds the way.
---@param map GFWalkMap
---@param px number  position in cells
---@param py number
---@param isWide boolean|nil  every floor of caves and buildings around, not only what is closest
---@return table<number, number> penalties  node id -> cost of reaching the point from it
local function surfacesNear(map, px, py, isWide)
    ---@type table<number, number>
    local found = {}
    local cx, cy = floor(px), floor(py)
    local last = isWide and WIDE_CELLS or SNAP_CELLS
    local ring = 0
    while ring <= last do
        for gx = cx - ring, cx + ring do
            local isEdge = abs(gx - cx) == ring
            for gy = cy - ring, cy + ring, isEdge and 1 or max(1, 2 * ring) do
                local dx, dy = gx + 0.5 - px, gy + 0.5 - py
                local penalty = math.sqrt(dx * dx + dy * dy) * (isWide and WIDE_PENALTY or SNAP_PENALTY)
                local layer = 0
                while true do
                    local id = nodeAt(map, gx, gy, layer)
                    if id and (layer > 0 or not isWide) then
                        found[id] = penalty
                        last = isWide and last or min(last, ring + 1)
                    elseif not id and layer > 0 then
                        break
                    end
                    layer = layer + 1
                end
            end
        end
        ring = ring + 1
    end
    return found
end

---@type table<string, table<number, boolean>>  side and continent -> cells
local enemyCells = {}

--- Cells in or near towns whose people attack the character.
---@param instance number
---@param map GFWalkMap
---@param pause fun()
---@return table<number, boolean>  gx * cells of the map + gy
local function enemiesOn(instance, map, pause)
    local side = UnitFactionGroup("player") == "Horde" and "A" or "H"
    local key = side .. instance
    if enemyCells[key] then
        return enemyCells[key]
    end
    local towns = ns.Towns.Of(side)
    while not towns do
        coroutine.yield()
        towns = ns.Towns.Of(side)
    end
    ---@type table<number, boolean>
    local cells = {}
    local yards, width = TILE_YARDS / map.size, map.ny * map.size
    local reachCells = floor(TOWN_YARDS / yards)
    for x, y in (towns[instance] or ""):gmatch("(%-?%d+),(%-?%d+)") do
        local cx = floor((tonumber(y) * ns.Towns.UNIT - map.x0) / yards)
        local cy = floor((tonumber(x) * ns.Towns.UNIT - map.y0) / yards)
        for dx = -reachCells, reachCells do
            local span = floor(math.sqrt(reachCells * reachCells - dx * dx))
            for gy = cy - span, cy + span do
                cells[(cx + dx) * width + gy] = true
            end
        end
        pause()
    end
    enemyCells[key] = cells
    return cells
end

-- Values of the symbols in Data/Roads.lua.
---@type table<number, number>
local SYMBOLS = {}
do
    local symbols = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
    for i = 1, #symbols do
        SYMBOLS[byte(symbols, i)] = i - 1
    end
end

---@type table<number, table<number, table<number, number>>>  continent -> tile -> cell -> share of road
local roadCells = {}
---@type table<number, number>
local NO_ROADS = {}

--- Reads the roads of a continent tile by tile, when the search gets there.
---@param instance number
---@return fun(k: number): table<number, number>
local function roadsOn(instance)
    local packed = ns.Roads[instance] or {}
    local tiles = roadCells[instance] or {}
    roadCells[instance] = tiles
    return function(k)
        local cells = tiles[k]
        if cells then
            return cells
        end
        local text = packed[k]
        cells = text and {} or NO_ROADS
        local cell = 0
        for i = 1, text and #text or 0, 3 do
            local high, low, share = byte(text, i, i + 2)
            local run = SYMBOLS[high] * 64 + SYMBOLS[low]
            if share ~= 65 then -- "A": no road
                for at = cell, cell + run - 1 do
                    cells[at] = min(1, SYMBOLS[share] / FULL_ROAD) -- also narrow and faint roads
                end
            end
            cell = cell + run
        end
        tiles[k] = cells
        return cells
    end
end

--- What makes a way dear besides its length.
---@class GFTerms
---@field start number|nil  the only node to begin at
---@field enemies table<number, boolean>
---@field swim number|nil  how much dearer water is, if not as usual
---@field roads (fun(k: number): table<number, number>)|nil  nil: the fastest way

--- How much dearer a cell is because it is not a road: 0 on a road.
---@param terms GFTerms
---@param map GFWalkMap
---@param gx number
---@param gy number
---@return number
local function offRoad(terms, map, gx, gy)
    if not terms.roads then
        return 0
    end
    local size = map.size
    local cells = terms.roads(floor(gx / size) * map.ny + floor(gy / size))
    return (OFFROAD_COST - 1) * (1 - (cells[(gx % size) * size + gy % size] or 0))
end

---@param heapF number[]
---@param heapId number[]
---@param count number
---@param f number
---@param id number
---@return number count
local function push(heapF, heapId, count, f, id)
    count = count + 1
    local i = count
    while i > 1 do
        local parent = floor(i / 2)
        if heapF[parent] <= f then
            break
        end
        heapF[i], heapId[i] = heapF[parent], heapId[parent]
        i = parent
    end
    heapF[i], heapId[i] = f, id
    return count
end

---@param heapF number[]
---@param heapId number[]
---@param count number
---@return number count
---@return number id
local function pop(heapF, heapId, count)
    local top = heapId[1]
    local f, id = heapF[count], heapId[count]
    heapF[count], heapId[count] = nil, nil
    count = count - 1
    if count > 0 then
        local i = 1
        while true do
            local child = i * 2
            if child > count then
                break
            end
            if child < count and heapF[child + 1] < heapF[child] then
                child = child + 1
            end
            if heapF[child] >= f then
                break
            end
            heapF[i], heapId[i] = heapF[child], heapId[child]
            i = child
        end
        heapF[i], heapId[i] = f, id
    end
    return count, top
end

--- The search itself. Runs inside a coroutine and calls pause() regularly.
---@param map GFWalkMap
---@param sx number  start and goal in cells
---@param sy number
---@param tx number
---@param ty number
---@param terms GFTerms
---@param isWide boolean  the goal may be missed by some yards
---@param pause fun()
---@return number[]|nil ids  nodes from start to goal
---@return number steps
---@return number cells  length of the way, water and enemy towns count more
local function search(map, sx, sy, tx, ty, terms, isWide, pause)
    local enemies, hasRoads = terms.enemies, terms.roads ~= nil
    local swimCost = terms.swim or SWIM_COST
    local weight = hasRoads and ROAD_WEIGHT or HEURISTIC_WEIGHT
    local starts, goals = terms.start and { [terms.start] = 0 } or surfacesNear(map, sx, sy), surfacesNear(map, tx, ty, isWide)
    if not next(starts) or not next(goals) then
        return nil, 0, 0
    end
    local size, ny, tileCells = map.size, map.ny, map.size * map.size
    local width = ny * size
    local goalX, goalY = tx - 0.5, ty - 0.5
    ---@type table<number, number>, table<number, number>, table<number, boolean>
    local cost, parent, closed = {}, {}, {}
    ---@type table<number, number>  part of the cost that is only a preference and takes no time
    local extra = {}
    ---@type number[], number[]
    local heapF, heapId = {}, {}
    local count = 0

    ---@param from number|nil
    ---@param id number
    ---@param gx number
    ---@param gy number
    ---@param newCost number
    ---@param newExtra number
    local function reach(from, id, gx, gy, newCost, newExtra)
        local known = cost[id]
        if known and known <= newCost then
            return
        end
        cost[id], parent[id], extra[id] = newCost, from, hasRoads and newExtra or nil
        local dx, dy = abs(gx - goalX), abs(gy - goalY)
        local estimate = dx > dy and dx + (DIAGONAL - 1) * dy or dy + (DIAGONAL - 1) * dx
        count = push(heapF, heapId, count, newCost + estimate * weight, id)
    end

    for id, penalty in pairs(starts) do
        local gx, gy = locate(map, id)
        reach(nil, id, gx, gy, penalty, 0)
    end

    local straight = max(abs(tx - sx), abs(ty - sy))
    local limit = min(MAX_STEPS, MIN_STEPS + STEPS_PER_CELL * straight)
    local steps = 0
    while count > 0 do
        local id
        count, id = pop(heapF, heapId, count)
        if id == GOAL then
            ---@type number[]
            local ids = {}
            local current = parent[GOAL]
            while current do
                ids[#ids + 1] = current
                current = parent[current]
            end
            for i = 1, floor(#ids / 2) do
                ids[i], ids[#ids + 1 - i] = ids[#ids + 1 - i], ids[i]
            end
            return ids, steps, cost[GOAL] - (extra[ids[#ids]] or 0)
        end
        if not closed[id] then
            closed[id] = true
            steps = steps + 1
            if steps > limit then
                return nil, steps, 0
            end
            if steps % CHECK_INTERVAL == 0 then
                pause()
            end
            local here, hereExtra = cost[id], extra[id] or 0
            local penalty = goals[id]
            if penalty and here + penalty < (cost[GOAL] or huge) then
                cost[GOAL], parent[GOAL] = here + penalty, id
                count = push(heapF, heapId, count, here + penalty, GOAL)
            end

            local k = floor(id / NODES_PER_TILE)
            local node = id - k * NODES_PER_TILE
            local tile = getTile(map, k) --[[@as GFTile]]
            local raw = tile.raw
            local cell = node < tileCells and node or tile.cellOf[node]
            local cx, cy = floor(cell / size), cell % size
            local baseX, baseY = floor(k / ny) * size, (k % ny) * size

            for layer = 0, 1 do
                local mask = byte(raw, (layer == 0 and tile.toBase or tile.toFloor) + node)
                if mask > 0 then
                    local directions = DIRECTIONS[mask]
                    for i = 1, #directions do
                        local direction = directions[i]
                        local nx, nyCell = cx + DX[direction], cy + DY[direction]
                        local target, surface
                        if layer == 0 and nx >= 0 and nyCell >= 0 and nx < size and nyCell < size then
                            local next = nx * size + nyCell
                            target, surface = id - node + next, byte(raw, tile.surface + next)
                        else
                            target, surface = nodeAt(map, baseX + nx, baseY + nyCell, layer)
                        end
                        if target and not closed[target] then
                            local gx, gy = baseX + nx, baseY + nyCell
                            local more = hasRoads and LENGTH[direction] * offRoad(terms, map, gx, gy) or 0
                            reach(id, target, gx, gy, here + more + LENGTH[direction]
                                * (surface == 2 and swimCost or 1) * (enemies[gx * width + gy] and ENEMY_COST or 1),
                                hereExtra + more)
                        end
                    end
                end
            end
            local links = tile.links[node]
            if links then
                local cellYards = TILE_YARDS / size
                for i = 1, #links, 4 do
                    local dx, dy, dear = links[i], links[i + 1], links[i + 3]
                    local target = nodeAt(map, baseX + cx + dx, baseY + cy + dy, links[i + 2])
                    if target and not closed[target] then
                        reach(id, target, baseX + cx + dx, baseY + cy + dy,
                            here + max(math.sqrt(dx * dx + dy * dy), dear / cellYards), hereExtra)
                    end
                end
            end
        end
    end
    return nil, steps, 0
end

---@param map GFWalkMap
---@param id number
---@param direction number  1..8
---@return number|nil id
---@return number|nil surface
local function stepTo(map, id, direction)
    local gx, gy, tile, node = locate(map, id)
    local bit = 2 ^ (direction - 1)
    local isFloor = node >= map.size * map.size
    for try = 1, 2 do
        -- Stay on the same kind of surface where both are open.
        local layer = (try == 1) == isFloor and 1 or 0
        local mask = byte(tile.raw, (layer == 0 and tile.toBase or tile.toFloor) + node)
        if floor(mask / bit) % 2 == 1 then
            return nodeAt(map, gx + DX[direction], gy + DY[direction], layer)
        end
    end
    return nil, nil
end

---@type table<number, number>  (dx + 1) * 3 + dy + 1 -> direction
local DIRECTION_OF = {}
for direction = 1, 8 do
    DIRECTION_OF[(DX[direction] + 1) * 3 + DY[direction] + 1] = direction
end

--- Can one walk straight from one node to another?
---@param map GFWalkMap
---@param from number
---@param to number
---@param terms GFTerms
---@param allowed number  how much open country the line may cross instead of a road
---@return boolean
local function isStraight(map, from, to, terms, allowed)
    local enemies, crossed = terms.enemies, 0
    local x, y, tile, node = locate(map, from)
    local tx, ty = locate(map, to)
    local surface = byte(tile.raw, tile.surface + node)
    local dx, dy = tx - x, ty - y
    local cells = max(abs(dx), abs(dy))
    if cells > MAX_STRAIGHT_CELLS then
        return false
    end
    local current = from
    local currentX, currentY = x, y
    local width = map.ny * map.size
    local isEnemy = enemies[x * width + y]
    for i = 1, cells do
        local nextX, nextY = floor(x + dx * i / cells + 0.5), floor(y + dy * i / cells + 0.5)
        local reached, reachedSurface = stepTo(map, current,
            DIRECTION_OF[(nextX - currentX + 1) * 3 + nextY - currentY + 1])
        if not reached or reachedSurface ~= surface or enemies[nextX * width + nextY] ~= isEnemy then
            return false
        end
        crossed = crossed + offRoad(terms, map, nextX, nextY)
        if crossed > allowed then
            return false
        end
        current, currentX, currentY = reached, nextX, nextY
    end
    return current == to
end

---@param map GFWalkMap
---@param ids number[]
---@param terms GFTerms
---@param pause fun()
---@return number[]
local function straighten(map, ids, terms, pause)
    local result = { ids[1] }
    local anchor = 1
    ---@type number[]  open country the way crosses up to each node
    local crossed = { 0 }
    for i = 2, #ids do
        local gx, gy = locate(map, ids[i])
        crossed[i] = crossed[i - 1] + offRoad(terms, map, gx, gy)
    end
    for i = 3, #ids do
        if not isStraight(map, ids[anchor], ids[i], terms, crossed[i] - crossed[anchor] + ROAD_SLACK) then
            anchor = i - 1
            result[#result + 1] = ids[anchor]
        end
        if i % 10 == 0 then
            pause()
        end
    end
    if #ids > 1 then
        result[#result + 1] = ids[#ids]
    end
    return result
end

-- Up and down there leads by lifts, so what cannot be walked to is not a cave: the closest floor may lie far below.
---@type table<number, boolean>
local CITIES = { [1453] = true, [1454] = true, [1455] = true, [1456] = true, [1457] = true, [1458] = true }

-- Goals with nothing beside them that can be reached, like a place in a cave under a mountain: the closest ground
-- is the top of the mountain. The way then ends at the closest place that can be reached. Remembered, because finding
-- out takes a long search.
---@type table<string, { instance: number, node: number, x: number, y: number, goalX: number, goalY: number }>
local closestTo = {}

--- Whether a point lies in the part around a goal that the map does not know.
---@param closest { x: number, y: number, goalX: number, goalY: number }
---@param x number
---@param y number
---@return boolean
local function isBeyond(closest, x, y)
    return (x - closest.goalX) ^ 2 + (y - closest.goalY) ^ 2 <= (closest.x - closest.goalX) ^ 2 + (closest.y - closest.goalY) ^ 2 + 1
end

---@param instance number
---@return boolean
function Router.HasMap(instance)
    return ns.Maps ~= nil and ns.Maps[instance] ~= nil
end

--- Searches a walking path; the callback never runs inside this call.
---@param from GFNode
---@param to GFNode
---@param callback fun(points: GFPathPoint[]|nil, steps: number, yards: number)  yards: in the time of a walk
---@param isGhost boolean|nil  a spirit walks on water, needs no road, and nobody attacks it
---@return fun() cancel
function Router.Find(from, to, callback, isGhost)
    local isCancelled = false
    local map = ns.Maps and ns.Maps[from.instance]
    local deadline = 0

    local function pause()
        if debugprofilestop() > deadline then
            coroutine.yield()
        end
    end

    local worker = coroutine.create(function()
        if not map or from.instance ~= to.instance then
            return nil, 0, 0
        end
        if cachedTiles > MAX_CACHED_TILES then
            cache, cachedTiles, roadCells = {}, 0, {}
        end
        local yards = TILE_YARDS / map.size
        local sx, sy = (from.wy - map.x0) / yards, (from.wx - map.y0) / yards
        local tx, ty = (to.wy - map.x0) / yards, (to.wx - map.y0) / yards
        ---@type GFTerms
        local terms = {
            enemies = isGhost and {} or enemiesOn(from.instance, map, pause),
            swim = isGhost and 1 or nil,
            roads = not isGhost and ns.Settings.Get("wayStyle") == "roads" and roadsOn(from.instance) or nil,
        }
        local goalKey = ("%d:%d:%d"):format(to.instance, floor(tx), floor(ty))
        local enemies, roads = terms.enemies, terms.roads
        --- Too long a search: better a plain way than none, and better one through an enemy town than none.
        ---@param isWide boolean
        ---@param first number  1 with roads, 2 without, 3 through enemy towns as well
        ---@return number[]|nil ids, number steps, number cells
        local function try(isWide, first)
            local ids, steps, cells = nil, 0, 0
            for level = first, 3 do
                if level > 1 or roads then
                    terms.roads = level == 1 and roads or nil
                    terms.enemies = level == 3 and {} or enemies
                    ids, steps, cells = search(map, sx, sy, tx, ty, terms, isWide, pause)
                    if ids or steps == 0 then
                        break
                    end
                end
            end
            return ids, steps, cells
        end

        local closest = closestTo[goalKey]
        if closest and isBeyond(closest, sx, sy) then
            return { { wx = to.wx, wy = to.wy, instance = to.instance } }, 1, math.sqrt((tx - sx) ^ 2 + (ty - sy) ^ 2) * yards
        elseif closest then
            tx, ty = closest.x, closest.y
        end
        -- Whoever stands in such a part comes out where the map begins again.
        for _, each in pairs(closestTo) do
            if each.instance == from.instance and isBeyond(each, sx, sy) then
                terms.start = each.node
            end
        end
        local ids, steps, cells = search(map, sx, sy, tx, ty, terms, false, pause)
        if not ids and steps > 0 then
            local level = roads and 2 or 3
            ---@type number[]|nil, number, number
            local nearIds, nearSteps, nearCells = nil, 0, 0
            if not closest and not CITIES[to.map] then
                nearIds, nearSteps, nearCells = try(true, 1)
            end
            if nearIds then
                -- Was it only too far? Then the goal can be reached from close by.
                -- Exactly from there: the unreachable ground may lie right above it.
                local last = nearIds[#nearIds]
                local gx, gy = locate(map, last)
                if not search(map, gx + 0.5, gy + 0.5, tx, ty, { enemies = {}, start = last }, false, pause) then
                    closestTo[goalKey] = { instance = to.instance, node = last, x = gx + 0.5, y = gy + 0.5, goalX = tx, goalY = ty }
                end
            end
            if not closestTo[goalKey] or closest then
                ids, steps, cells = try(false, level)
            end
            if not ids then
                ids, steps, cells = nearIds, nearSteps, nearCells
            end
        end
        if not ids then
            return nil, steps, 0
        end
        ---@type GFPathPoint[]
        local points = {}
        for i, id in ipairs(straighten(map, ids, terms, pause)) do
            local gx, gy = locate(map, id)
            points[i] = {
                wx = map.y0 + (gy + 0.5) * yards, wy = map.x0 + (gx + 0.5) * yards, instance = from.instance,
            }
        end
        return points, steps, cells * yards
    end)

    local function resume()
        if isCancelled then
            return
        end
        if InCombatLockdown() then
            C_Timer.After(COMBAT_WAIT, resume)
            return
        end
        deadline = debugprofilestop() + FRAME_MILLISECONDS
        local isOk, points, steps, length = coroutine.resume(worker)
        if not isOk then
            callback(nil, 0, 0)
            geterrorhandler()(points)
        elseif coroutine.status(worker) == "dead" then
            callback(points, steps, length)
        else
            C_Timer.After(0, resume)
        end
    end
    C_Timer.After(0, resume)
    return function() isCancelled = true end
end
