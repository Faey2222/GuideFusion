local _, ns = ...

-- Turns the straight walking legs of a journey into real walking paths.
---@class GFWalks
local Walks = {}
ns.Walks = Walks

local Journey, Router = ns.Journey, ns.Router

-- Below this a straight line is as good as a path.
local MIN_YARDS = 15
-- Nobody walks farther; such legs lack a flight or boat in the guide.
local MAX_YARDS = 5000

---@type table<string, GFPath|false>  false: no path exists
local cache = {}
local routeToken = 0
---@type fun()|nil
local cancelSearch

---@param from GFNode|nil
---@param to GFNode
---@return boolean
local function needsPath(from, to)
    if not from or to.mode ~= "walk" then
        return false
    end
    local yards = Journey.Distance(from, to)
    return yards ~= nil and yards >= MIN_YARDS and yards <= MAX_YARDS
        and Router.HasMap(from.instance)
end

---@param from GFNode
---@param to GFNode
---@return string
local function cacheKey(from, to)
    return ("%s:%d:%.0f:%.0f:%.0f:%.0f"):format(ns.Settings.Get("wayStyle"), from.instance, from.wx, from.wy, to.wx, to.wy)
end

---@param from GFNode
---@param to GFNode
---@param path GFPath|false
local function apply(from, to, path)
    to.path = path or nil
    to.isPathless = not path
end

--- Finds the path of a single leg, independent of Walks.Route.
---@param from GFNode
---@param to GFNode
---@param onDone fun(isNew: boolean)  isNew: the leg got a path
---@return fun() cancel
function Walks.FindLeg(from, to, onDone)
    local isCancelled = false
    ---@type fun()|nil
    local cancel
    if to.path or to.isPathless or not needsPath(from, to) then
        C_Timer.After(0, function()
            if not isCancelled then
                onDone(false)
            end
        end)
        return function() isCancelled = true end
    end
    local key = cacheKey(from, to)
    ---@param path GFPath|false
    local function finish(path)
        cache[key] = path
        apply(from, to, path)
        onDone(path ~= false)
    end
    local known = cache[key]
    if known ~= nil then
        C_Timer.After(0, function()
            if not isCancelled then
                finish(known)
            end
        end)
    else
        cancel = Router.Find(from, to, function(points)
            finish(points and Journey.MakePath(from, to, points) or false)
        end)
    end
    return function()
        isCancelled = true
        if cancel then
            cancel()
        end
    end
end

--- The character wants other ways now: everything found so far is open again.
---@param journey GFJourney
function Walks.Forget(journey)
    for _, node in ipairs(journey.nodes) do
        node.path, node.isPathless = nil, nil
    end
end

--- Searches the open legs one by one, those next in playback first.
---@param journey GFJourney
---@param currentIndex fun(): number
---@param onProgress fun(done: number, total: number, pathless: number)
function Walks.Route(journey, currentIndex, onProgress)
    Walks.Stop()
    local token = routeToken
    local nodes = journey.nodes
    ---@type table<number, boolean>
    local open = {}
    local total, done, pathless = 0, 0, 0
    for i, node in ipairs(nodes) do
        local from = nodes[i - 1]
        if needsPath(from, node) then
            total = total + 1
            local known = cache[cacheKey(from, node)]
            if known ~= nil then
                apply(from, node, known)
            end
            if node.path or node.isPathless then
                done = done + 1
                pathless = pathless + (node.isPathless and 1 or 0)
            else
                open[i] = true
            end
        end
    end
    onProgress(done, total, pathless)

    ---@return number|nil
    local function nextLeg()
        local start = currentIndex()
        for i = start + 1, #nodes do
            if open[i] then return i end
        end
        for i = 1, start do
            if open[i] then return i end
        end
        return nil
    end

    local function searchNext()
        if token ~= routeToken then
            return
        end
        local index = nextLeg()
        if not index then
            return
        end
        local from, to = nodes[index - 1], nodes[index]
        cancelSearch = Router.Find(from, to, function(points)
            if token ~= routeToken then
                return
            end
            cancelSearch = nil
            local path = points and Journey.MakePath(from, to, points) or false
            cache[cacheKey(from, to)] = path
            apply(from, to, path)
            open[index] = nil
            done = done + 1
            pathless = pathless + (path and 0 or 1)
            onProgress(done, total, pathless)
            C_Timer.After(0, searchNext)
        end)
    end
    C_Timer.After(0, searchNext)
end

function Walks.Stop()
    routeToken = routeToken + 1
    if cancelSearch then
        cancelSearch()
        cancelSearch = nil
    end
end
