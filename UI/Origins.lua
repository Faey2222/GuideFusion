local _, ns = ...

local L, Theme, Sources, Routes = ns.L, ns.Theme, ns.Sources, ns.Routes

-- Which addon the guides come from, for the lists of the window and the menu.
---@class GFOrigins
local Origins = {}
ns.Origins = Origins

---@class GFGuideOrigin
---@field key string
---@field title string  name of the addon the guides come from
---@field rank number   own routes, those taken over from other addons, then the guide addons

--- Where a guide comes from.
---@param ref GFGuideRef
---@return GFGuideOrigin
function Origins.Of(ref)
    local isRoute = Routes.Of(ref) ~= nil
    local name = isRoute and Routes.OriginName(ref) or nil
    if isRoute and not name then
        return { key = "route:", title = L.OWN_ROUTES, rank = 0 }
    end
    -- A route taken over stands with what its addon still offers.
    for i, source in ipairs(Sources.Available()) do
        if isRoute and source.title == name or not isRoute and source.id == ref.sourceId then
            return { key = source.id, title = source.title, rank = 1 + i }
        end
    end
    return { key = "route:" .. (name or ref.sourceId), title = name or ref.sourceId, rank = 1 }
end

---@param a GFGuideOrigin
---@param b GFGuideOrigin
---@return boolean
function Origins.IsBefore(a, b)
    if a.rank ~= b.rank then
        return a.rank < b.rank
    end
    return a.title < b.title
end

---@class GFOriginEntries
---@field origin GFGuideOrigin
---@field entries { group: GFGuideGroup, route: GFRoute|nil }[]

--- The groups below the addons they come from.
---@param entries { group: GFGuideGroup, route: GFRoute|nil }[]
---@return GFOriginEntries[]
function Origins.Sort(entries)
    ---@type GFOriginEntries[]
    local sections = {}
    ---@type table<string, GFOriginEntries>
    local known = {}
    for _, entry in ipairs(entries) do
        local origin = Origins.Of(entry.group.refs[1])
        if not known[origin.key] then
            known[origin.key] = { origin = origin, entries = {} }
            sections[#sections + 1] = known[origin.key]
        end
        table.insert(known[origin.key].entries, entry)
    end
    table.sort(sections, function(a, b) return Origins.IsBefore(a.origin, b.origin) end)
    return sections
end

--- Everything the addons offer, in groups. What the player has saved is not among it, but a
--- route made from a catalog keeps the place it had there.
---@return GFGuideGroup[]
function Origins.Offered()
    ---@type GFGuideRef[]
    local plain = {}
    ---@type GFGuideGroup[]
    local listed = {}
    for _, source in ipairs(Sources.Available()) do
        if source.isCatalog then
            local group = { name = source.group, refs = source.GetOffers(), hasDungeons = true }
            listed[#listed + 1] = #group.refs > 0 and group or nil
        else
            for _, ref in ipairs(source.GetGuides()) do
                if not Routes.Of(ref) then
                    plain[#plain + 1] = ref
                end
            end
        end
    end
    local groups = ns.DungeonIndex.Groups(plain)
    for _, group in ipairs(listed) do
        groups[#groups + 1] = group
    end
    return groups
end

--- Whether the character is done with every guide of a series.
---@param group GFGuideGroup
---@return boolean
function Origins.IsCompleted(group)
    for _, ref in ipairs(group.refs) do
        if not ns.Progress.IsCompleted(ref) then
            return false
        end
    end
    return #group.refs > 0
end

---@param group GFGuideGroup
---@param ref GFGuideRef
---@return boolean
function Origins.Holds(group, ref)
    for _, each in ipairs(group.refs) do
        if each.id == ref.id then
            return true
        end
    end
    return false
end

---@class GFOriginRefs
---@field origin GFGuideOrigin
---@field refs GFGuideRef[]

--- Single guides below the addons they come from. Their order stays.
---@param refs GFGuideRef[]
---@return GFOriginRefs[]
function Origins.Split(refs)
    ---@type { group: GFGuideGroup }[]
    local entries = {}
    for i, ref in ipairs(refs) do
        entries[i] = { group = { name = ref.group, refs = { ref }, hasDungeons = false } }
    end
    ---@type GFOriginRefs[]
    local sections = {}
    for i, section in ipairs(Origins.Sort(entries)) do
        sections[i] = { origin = section.origin, refs = {} }
        for j, entry in ipairs(section.entries) do
            sections[i].refs[j] = entry.group.refs[1]
        end
    end
    return sections
end

--- Name of a series below the title of its addon, which need not say it again.
---@param name string
---@param origin GFGuideOrigin|nil
---@return string
function Origins.SeriesName(name, origin)
    local label, prefix = Theme.SeriesName(name), origin and origin.title .. ": "
    if prefix and label:sub(1, #prefix) == prefix then
        return label:sub(#prefix + 1)
    end
    return label
end
