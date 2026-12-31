local _, ns = ...

local L, Theme, Sources, Settings = ns.L, ns.Theme, ns.Sources, ns.Settings
local Routes, DungeonIndex, Advisor = ns.Routes, ns.DungeonIndex, ns.Advisor
local Origins = ns.Origins

-- Changes the running guide without opening the window: recommended ones, all guides by
-- addon and series, and the way to adapt the current one.
---@class GFGuideMenu
---@field menu GFMenu|nil
local GuideMenu = {}
ns.GuideMenu = GuideMenu

local MAX_RECOMMENDED = 3

-- Whether what is picked opens beside the running guide.
local opensTab = false

---@param ref GFGuideRef
local function start(ref)
    if opensTab then
        ns.Tabs.Report(ns.Tabs.Open(ref))
        return
    end
    local ok, err = Sources.Activate(ref)
    if ok then
        Settings.PlaySound("start")
    else
        ns.Notice.Fail(tostring(err))
    end
end

---@param ref GFGuideRef
---@param activeId string|nil
---@return GFMenuRow
local function guideRow(ref, activeId)
    local name, range, fit = Theme.GuideName(ref.name, ref)
    return {
        text = name, badge = range or Theme.NO_LEVELS, badgeColor = fit,
        color = ref.id == activeId and Theme.colors.accent or nil, isDone = ns.Progress.IsCompleted(ref),
        onClick = function()
            if ref.id ~= activeId then
                start(ref)
            end
        end,
    }
end

--- The chapters of one series.
---@param group GFGuideGroup
---@param route GFRoute|nil
---@return GFMenuRow[]
---@return number|nil active
local function groupRows(group, route)
    local active = Sources.GetActive()
    ---@type GFMenuRow[], number|nil
    local rows, current = {}, nil
    for i, ref in ipairs(group.refs) do
        rows[i] = guideRow(ref, active and active.id)
        if active and active.id == ref.id then
            current = i
        end
    end
    if route then
        rows[#rows + 1] = { isRule = true }
        rows[#rows + 1] = {
            text = L.GUIDE_DELETE, icon = "trash", submenu = function() return ns.MainWindow:DeleteRows(route) end,
        }
    end
    return rows, current
end

--- Series that open the menu with their chapters.
---@param rows GFMenuRow[]
---@param entries { group: GFGuideGroup, route: GFRoute|nil }[]
---@param origin GFGuideOrigin|nil  if they stand in the menu of their addon
---@return number|nil active  row of the running one
local function addSeries(rows, entries, origin)
    local active, current = Sources.GetActive(), nil
    for _, entry in ipairs(entries) do
        local group, route = entry.group, entry.route
        local isActive = active ~= nil and Origins.Holds(group, active)
        rows[#rows + 1] = {
            text = route and Theme.RouteName(route.name) or Origins.SeriesName(group.name, origin),
            icon = route and "waypoint" or "book", color = isActive and Theme.colors.accent or nil,
            isDone = Origins.IsCompleted(group),
            submenu = function() return groupRows(group, route) end,
        }
        current = isActive and #rows or current
    end
    return current
end

---@param isNewTab boolean|nil
---@return GFMenuRow[]
function GuideMenu.Rows(isNewTab)
    opensTab = isNewTab == true
    local refs, active = Sources.GetGuides(), Sources.GetActive()
    ---@type GFMenuRow[]
    local rows = {}
    if opensTab then
        rows[1] = { text = L.TAB_NEW_TITLE }
    elseif active then
        rows[1] = { text = active.name }
        rows[2] = Sources.CanAdapt(active) and {
            text = L.OPTIMIZE_GUIDE, icon = "gear", color = Theme.colors.accent,
            onClick = function() ns.MainWindow:OptimizeActive() end,
        } or nil
    end
    if #refs == 0 then
        rows[#rows + 1] = { text = Sources.EmptyHint() }
        if ns.QuestData.IsAvailable() then
            rows[#rows + 1] = { text = L.IDEAL_MENU, icon = "plus", onClick = function() ns.MainWindow:OpenIdeal() end }
        end
        return rows
    end
    local isTitled = false
    ---@type GFGuideRef[]
    local ready = {} -- few places, so nothing that only becomes a guide when it starts
    for _, ref in ipairs(refs) do
        if not Sources.Get(ref.sourceId).isCatalog then
            ready[#ready + 1] = ref
        end
    end
    for i, advice in ipairs(Advisor.Recommend(ready, UnitLevel("player"))) do
        if i > MAX_RECOMMENDED then
            break
        end
        if not isTitled then
            isTitled = true
            rows[#rows + 1] = { text = L.RECOMMENDED_GUIDES }
        end
        rows[#rows + 1] = guideRow(advice.ref, active and active.id)
    end
    rows[#rows + 1] = { isRule = true }
    rows[#rows + 1] = { text = L.IDEAL_MENU, icon = "plus", onClick = function() ns.MainWindow:OpenIdeal() end }
    rows[#rows + 1] = { text = L.MORE_RECOMMENDED, icon = "gem", onClick = function() ns.MainWindow:OpenRecommended() end }
    ---@type { group: GFGuideGroup, route: GFRoute }[]
    local own = {}
    for _, group in ipairs(DungeonIndex.Groups(refs)) do
        local route = Routes.Of(group.refs[1])
        own[#own + 1] = route and { group = group, route = route } or nil
    end
    if #own > 0 then
        rows[#rows + 1] = {
            text = L.OWN_ROUTES, icon = "route", submenu = function()
                ---@type GFMenuRow[]
                local routes = {}
                return routes, addSeries(routes, own, nil)
            end,
        }
    end
    ---@type { group: GFGuideGroup }[]
    local entries = {}
    for i, group in ipairs(Origins.Offered()) do
        entries[i] = { group = group }
    end
    if #entries == 0 then
        return rows
    end
    rows[#rows + 1] = { text = L.ALL_GUIDES }
    local sections = Origins.Sort(entries)
    if #sections == 1 then
        addSeries(rows, entries, nil)
        return rows
    end
    local running = active and Origins.Of(active).key
    for _, section in ipairs(sections) do
        local origin = section.origin
        rows[#rows + 1] = {
            text = origin.title, icon = "book",
            color = origin.key == running and Theme.colors.accent or nil,
            submenu = function()
                ---@type GFMenuRow[]
                local series = {}
                return series, addSeries(series, section.entries, origin)
            end,
        }
    end
    return rows
end

---@param isNewTab boolean|nil
function GuideMenu.Show(isNewTab)
    GuideMenu.menu = GuideMenu.menu or ns.Menu.New(UIParent)
    GuideMenu.menu:Show(GuideMenu.Rows(isNewTab))
end
