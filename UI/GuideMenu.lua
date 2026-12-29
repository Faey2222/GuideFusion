local _, ns = ...

local L, Theme, Sources, Settings = ns.L, ns.Theme, ns.Sources, ns.Settings
local Routes, DungeonIndex, Advisor = ns.Routes, ns.DungeonIndex, ns.Advisor

-- Changes the running guide without opening the window: recommended ones, all guides by
-- series, and the way to adapt the current one.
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
    local source = Sources.Get(ref.sourceId)
    if not source then
        return
    end
    local ok, err = source.Activate(ref)
    if ok then
        Settings.PlaySound("start")
    else
        print("|cff18d2ffGuideFusion|r: " .. tostring(err))
    end
end

---@param ref GFGuideRef
---@param activeId string|nil
---@return GFMenuRow
local function guideRow(ref, activeId)
    local name, range, fit = Theme.GuideName(ref.name, ref)
    return {
        text = name, badge = range or Theme.NO_LEVELS, badgeColor = fit,
        color = ref.id == activeId and Theme.colors.accent or nil,
        onClick = function()
            if ref.id ~= activeId then
                start(ref)
            end
        end,
    }
end

--- The chapters of one series.
---@param group GFGuideGroup
---@return GFMenuRow[]
---@return number|nil active
local function groupRows(group)
    local active = Sources.GetActive()
    ---@type GFMenuRow[], number|nil
    local rows, current = {}, nil
    for i, ref in ipairs(group.refs) do
        rows[i] = guideRow(ref, active and active.id)
        if active and active.id == ref.id then
            current = i
        end
    end
    local route = Routes.Of(group.refs[1])
    if route then
        rows[#rows + 1] = { isRule = true }
        rows[#rows + 1] = {
            text = L.GUIDE_DELETE, icon = "trash", submenu = function() return ns.MainWindow:DeleteRows(route) end,
        }
    end
    return rows, current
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
        rows[2] = {
            text = L.OPTIMIZE_GUIDE, icon = "gear", color = Theme.colors.accent,
            onClick = function() ns.MainWindow:OptimizeActive() end,
        }
    end
    if #refs == 0 then
        rows[#rows + 1] = { text = Sources.EmptyHint() }
        if ns.QuestData.IsAvailable() then
            rows[#rows + 1] = { text = L.IDEAL_MENU, icon = "plus", onClick = function() ns.MainWindow:OpenIdeal() end }
        end
        return rows
    end
    local isTitled = false
    for i, advice in ipairs(Advisor.Recommend(refs, UnitLevel("player"))) do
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
    rows[#rows + 1] = { text = L.ALL_GUIDES }
    for _, group in ipairs(DungeonIndex.Groups(refs)) do
        local route = Routes.Of(group.refs[1])
        local title = route and Theme.RouteName(route.name) or Theme.SeriesName(group.name)
        rows[#rows + 1] = {
            text = title, icon = route and "waypoint" or "book",
            color = active and active.group == group.name and Theme.colors.accent or nil,
            submenu = function() return groupRows(group) end,
        }
    end
    return rows
end

---@param isNewTab boolean|nil
function GuideMenu.Show(isNewTab)
    GuideMenu.menu = GuideMenu.menu or ns.Menu.New(UIParent)
    GuideMenu.menu:Show(GuideMenu.Rows(isNewTab))
end
