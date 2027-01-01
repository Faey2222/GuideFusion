local _, ns = ...

local Sources, Settings = ns.Sources, ns.Settings

-- Several guides kept open side by side, for each character. Only the active one leads:
-- arrow, map and buttons follow it. The guide addon remembers the step of each by itself.
---@class GFOpenGuides
local Tabs = {}
ns.Tabs = Tabs

Tabs.MAX = 5

---@class GFOpenGuide
---@field id string
---@field sourceId string
---@field name string
---@field group string

---@return { list: GFOpenGuide[], active: number }
local function store()
    GuideFusionRoutes = GuideFusionRoutes or {}
    GuideFusionRoutes.tabs = GuideFusionRoutes.tabs or { list = {}, active = 0 }
    return GuideFusionRoutes.tabs
end

---@param ref GFGuideRef
---@return GFOpenGuide
local function entryOf(ref)
    return { id = ref.id, sourceId = ref.sourceId, name = ref.name, group = ref.group }
end

---@return GFOpenGuide[] list
---@return number active
function Tabs.List()
    return store().list, store().active
end

--- The guide of a tab as it is now. A route that was planned anew may have other chapters.
---@param entry GFOpenGuide
---@return GFGuideRef|nil
function Tabs.RefOf(entry)
    ---@type GFGuideRef|nil
    local fallback
    for _, ref in ipairs(Sources.GetGuides()) do
        if ref.sourceId == entry.sourceId then
            if ref.id == entry.id then
                return ref
            elseif ref.group == entry.group and ns.Routes.Of(ref) then
                fallback = fallback or ref
            end
        end
    end
    return fallback
end

--- Follows the guide addon: a guide that is open already gets the focus, any other one takes
--- the place of the current one, like the next chapter after the last step.
function Tabs.Sync()
    local ref, tabs = Sources.GetActive(), store()
    if not ref then
        return
    end
    local current = tabs.list[tabs.active]
    if current and current.id == ref.id then
        return
    end
    for i, entry in ipairs(tabs.list) do
        if entry.id == ref.id then
            tabs.active = i
            return
        end
    end
    tabs.active = math.max(1, math.min(tabs.active, #tabs.list))
    tabs.list[tabs.active] = entryOf(ref)
end

--- Whether a guide has a tab. Of an own route any chapter counts.
---@param ref GFGuideRef
---@return boolean
function Tabs.Has(ref)
    for _, entry in ipairs(store().list) do
        if entry.id == ref.id or entry.sourceId == ref.sourceId and entry.group == ref.group and ns.Routes.Of(ref) then
            return true
        end
    end
    return false
end

--- Opens a guide beside the others and makes it the active one.
---@param wanted GFGuideRef
---@param start (fun(): boolean, string|nil)|nil  starts it in another way than usual
---@return boolean
---@return string|nil err
function Tabs.Open(wanted, start)
    Tabs.Sync()
    local tabs = store()
    local ref, problem = wanted, nil
    if #tabs.list < Tabs.MAX then
        ref, problem = Sources.Adopt(wanted)
    end
    if not ref then
        return false, problem
    end
    for i, entry in ipairs(tabs.list) do
        if entry.id == ref.id then
            return Tabs.Select(i)
        end
    end
    if #tabs.list >= Tabs.MAX then
        return false, ns.L.TAB_FULL:format(Tabs.MAX)
    end
    local before = tabs.active
    tabs.list[#tabs.list + 1] = entryOf(ref)
    tabs.active = #tabs.list
    local ok, err
    if start then
        ok, err = start()
        tabs.active = #tabs.list -- saving a route may have looked for the running guide meanwhile
    else
        ok, err = Sources.Activate(ref)
    end
    if not ok then
        tabs.list[#tabs.list], tabs.active = nil, before
    end
    return ok, err
end

---@param index number
---@return boolean
---@return string|nil err
function Tabs.Select(index)
    local tabs = store()
    local entry = tabs.list[index]
    if not entry then
        return false, nil
    elseif index == tabs.active then
        return true, nil
    end
    local ref = Tabs.RefOf(entry)
    if not ref then
        Tabs.Close(index)
        return false, ns.L.GUIDE_GONE
    end
    local before = tabs.active
    tabs.active, tabs.list[index] = index, entryOf(ref)
    local ok, err = Sources.Activate(ref, true)
    if not ok then
        tabs.active = before
    end
    return ok, err
end

--- Closes a tab, the guide itself stays. The last one cannot be closed.
---@param index number
---@return boolean
---@return string|nil err
function Tabs.Close(index)
    local tabs = store()
    if #tabs.list < 2 or not tabs.list[index] then
        return false, nil
    end
    if index == tabs.active then
        local ok, err = Tabs.Select(index < #tabs.list and index + 1 or index - 1)
        if not ok then
            return false, err
        end
    end
    table.remove(tabs.list, index)
    if tabs.active > index then
        tabs.active = tabs.active - 1
    end
    return true, nil
end

--- Takes away the tab of a guide that is over, even the last one. The guide beside it goes on.
---@param id string  of the guide
function Tabs.Finish(id)
    local tabs = store()
    for i, entry in ipairs(tabs.list) do
        if entry.id == id then
            if not Tabs.Close(i) then
                table.remove(tabs.list, i)
                tabs.active = 0 -- none of the others could be started
            end
            return
        end
    end
end

--- What the player clicked on, with sound or complaint.
---@param ok boolean
---@param err string|nil
function Tabs.Report(ok, err)
    if ok then
        Settings.PlaySound("switch")
    elseif err then
        ns.Notice.Fail(err)
    end
end
