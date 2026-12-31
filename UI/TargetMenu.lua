local _, ns = ...

local L, Theme, Trip, Geo, Services = ns.L, ns.Theme, ns.Trip, ns.Geo, ns.Services

-- Leads to places outside the guide: the nearest flight master, a point on the map.
---@class GFTargetMenu
local TargetMenu = {}
ns.TargetMenu = TargetMenu

---@type GFMenu|nil
local menu

---@param text string
local function refuse(text)
    ns.Notice.Announce("compass", L.SERVICES, text, nil, true)
end

---@param target GFNode
---@param kind string|nil  what kind of place it is
local function lead(target, kind)
    if not (target.wx and target.instance) then
        refuse(L.TARGET_IMPOSSIBLE)
        return
    end
    Trip.SetTarget(target)
    local zone = target.map and Geo.MapName(target.map)
    local isNamed = zone and target.title:find(zone, 1, true)
    ns.Notice.Announce("pin", L.TARGET .. (kind and "  ·  " .. kind or ""), target.title, not isNamed and zone or nil)
end

TargetMenu.LeadTo = lead

--- Leads to a point the player clicked on a map.
---@param map number
---@param x number  0..1
---@param y number  0..1
function TargetMenu.LeadToPoint(map, x, y)
    local target = Geo.NewTarget(map, x, y, L.TARGET)
    target.title = ("%s (%d, %d)"):format(Geo.MapName(target.map), target.x * 100, target.y * 100)
    lead(target)
end

--- Leads to a place of a guide.
---@param node GFNode
function TargetMenu.LeadToNode(node)
    lead({
        map = node.map, x = node.x, y = node.y, wx = node.wx, wy = node.wy, instance = node.instance,
        mode = "walk", kind = "target", step = 0, chapter = 0, title = ns.Arrow.GoalText(node), text = node.text,
    })
end

---@param key GFService
local function leadToService(key)
    local player = Trip.PlayerPoint()
    if not player then
        refuse(L.TARGET_IMPOSSIBLE)
        return
    end
    Services.Find(key, player, function(target)
        if target then
            lead(target, L["SERVICE_" .. key])
        else
            refuse(L.SERVICE_NONE)
        end
    end)
end

---@param rows GFMenuRow[]
---@return GFMenuRow[]
local function withEnd(rows)
    if Trip.target then
        rows[#rows + 1] = { isRule = true }
        rows[#rows + 1] = { text = L.TARGET_END, color = Theme.kinds.complete, onClick = function() Trip.SetTarget(nil) end }
    end
    return rows
end

---@param rows GFMenuRow[]
local function show(rows)
    menu = menu or ns.Menu.New(UIParent)
    menu:Show(withEnd(rows))
end

--- The nearest service of each kind.
---@return GFMenuRow[]
local function serviceRows()
    ---@type GFMenuRow[]
    local rows = {}
    for _, key in ipairs(ns.QuestData.IsAvailable() and Services.List() or {}) do
        rows[#rows + 1] = { text = L["SERVICE_" .. key], onClick = function() leadToService(key) end }
    end
    return #rows > 0 and rows or { { text = L.NEEDS_QUESTIEDB } }
end

--- For the menu beside another one, whose row is the heading.
---@return GFMenuRow[]
function TargetMenu.Rows()
    return withEnd(serviceRows())
end

function TargetMenu.Show()
    local rows = serviceRows()
    if rows[1].onClick then
        table.insert(rows, 1, { text = L.SERVICES })
    end
    show(rows)
end

--- Menu of a sign on the map.
---@param node GFNode
function TargetMenu.ShowFor(node)
    show({
        { text = Theme.SignText(node) },
        { text = L.TARGET_HERE, onClick = function() TargetMenu.LeadToNode(node) end },
    })
end
