local _, ns = ...

-- Knows which guides visit dungeons, and the levels of those that do not name them. Finding
-- out means reading every guide once, so it happens in small steps in the background. Only
-- the result (dungeon names, levels) is remembered between sessions, never guide content.

---@class GFDungeonInfo
---@field revision string
---@field visited string[]
---@field optional string[]
---@field low number|nil   levels of its quests, if the name tells none
---@field high number|nil

---@class GFDungeonIndex
local Index = {}
ns.DungeonIndex = Index

local SCAN_INTERVAL = 0.02
local COMBAT_WAIT = 1

local scanToken = 0
---@type table<string, boolean>  guides that could not be read, not retried this session
local unreadable = {}

-- A few quests far off the others do not count: this share at both ends.
local OUTLIERS = 0.1
---@type table<string, boolean>  guides whose levels were looked up in this session
local isMeasured = {}

---@param name string
---@return boolean
function Index.NamesLevels(name)
    return name:find("^%d+%s*%-%s*%d+%s") ~= nil
end

--- Levels of the quests of a guide.
---@param ids number[]
---@return number|nil low   nil if fewer than half of them are known
---@return number|nil high
local function measure(ids)
    ---@type number[]
    local levels = {}
    for _, id in ipairs(ids) do
        levels[#levels + 1] = ns.QuestData.Level(id)
    end
    if #levels == 0 or #levels < #ids / 2 then
        return nil, nil
    end
    table.sort(levels)
    local skipped = math.floor(#levels * OUTLIERS)
    return levels[1 + skipped], levels[#levels - skipped]
end

---@param ref GFGuideRef
---@return string
local function cacheKey(ref)
    return ref.sourceId .. ":" .. ref.id
end

---@param ref GFGuideRef
---@return GFDungeonInfo|nil  nil while unknown
function Index.Get(ref)
    local info = GuideFusionDB.dungeons and GuideFusionDB.dungeons[cacheKey(ref)]
    return info and info.revision == ref.revision and info or nil
end

---@param refs GFGuideRef[]
---@return GFGuideRef[]
function Index.Pending(refs)
    ---@type GFGuideRef[]
    local pending = {}
    for _, ref in ipairs(refs) do
        local info, key = Index.Get(ref), cacheKey(ref)
        local lacksLevels = info ~= nil and not info.low and not isMeasured[key]
            and not Index.NamesLevels(ref.name) and ns.QuestData.IsAvailable()
        if (not info or lacksLevels) and not unreadable[key] then
            pending[#pending + 1] = ref
        end
    end
    return pending
end

--- Reads all unknown guides one by one. Pauses in combat.
---@param refs GFGuideRef[]
---@param onProgress fun(done: number, total: number, following: GFGuideRef|nil)
function Index.Scan(refs, onProgress)
    scanToken = scanToken + 1
    local token = scanToken
    local pending = Index.Pending(refs)
    local position = 1

    local function step()
        local ref = pending[position]
        if token ~= scanToken or not ref then
            return
        end
        if not InCombatLockdown() then
            local source = ns.Sources.Get(ref.sourceId)
            local chapter = source and source.ReadChapter(ref)
            if chapter then
                ns.Progress.Remember(ref, chapter.questIds, chapter.steps)
                local low, high
                if not Index.NamesLevels(ref.name) then
                    low, high = measure(chapter.questIds or {})
                end
                isMeasured[cacheKey(ref)] = true
                GuideFusionDB.dungeons = GuideFusionDB.dungeons or {}
                GuideFusionDB.dungeons[cacheKey(ref)] = {
                    revision = ref.revision,
                    visited = chapter.dungeons,
                    optional = chapter.skippedDungeons,
                    low = low, high = high,
                }
            else
                unreadable[cacheKey(ref)] = true
            end
            position = position + 1
            onProgress(position - 1, #pending, pending[position])
        end
        C_Timer.After(InCombatLockdown() and COMBAT_WAIT or SCAN_INTERVAL, step)
    end
    C_Timer.After(SCAN_INTERVAL, step)
end

--- Forgets what is known, so that everything is read again.
function Index.Forget()
    Index.Stop()
    GuideFusionDB.dungeons = nil
    unreadable, isMeasured = {}, {}
end

function Index.Stop()
    scanToken = scanToken + 1
end

---@class GFGuideGroup
---@field name string
---@field refs GFGuideRef[]
---@field hasDungeons boolean

--- A guide group belongs together, so one dungeon chapter marks the whole group.
---@param refs GFGuideRef[]  sorted by group
---@return GFGuideGroup[]
function Index.Groups(refs)
    ---@type GFGuideGroup[]
    local groups = {}
    for _, ref in ipairs(refs) do
        local group = groups[#groups]
        if not group or group.name ~= ref.group then
            group = { name = ref.group, refs = {}, hasDungeons = false }
            groups[#groups + 1] = group
        end
        group.refs[#group.refs + 1] = ref
        local info = Index.Get(ref)
        group.hasDungeons = group.hasDungeons or (info ~= nil and #info.visited > 0)
    end
    return groups
end

---@class GFDungeonEntry
---@field name string
---@field visitedBy GFGuideRef[]
---@field optionalIn GFGuideRef[]

--- The other way round: every known dungeon with the guides that lead there.
---@param refs GFGuideRef[]
---@return GFDungeonEntry[]  sorted by name
function Index.Dungeons(refs)
    ---@type GFDungeonEntry[]
    local entries = {}
    ---@type table<string, GFDungeonEntry>
    local byName = {}

    ---@param names string[]
    ---@param field "visitedBy"|"optionalIn"
    ---@param ref GFGuideRef
    local function collect(names, field, ref)
        for _, name in ipairs(names) do
            local entry = byName[name]
            if not entry then
                entry = { name = name, visitedBy = {}, optionalIn = {} }
                byName[name], entries[#entries + 1] = entry, entry
            end
            local list = entry[field]
            if list[#list] ~= ref then
                list[#list + 1] = ref
            end
        end
    end
    for _, ref in ipairs(refs) do
        local info = Index.Get(ref)
        if info then
            collect(info.visited, "visitedBy", ref)
            collect(info.optional, "optionalIn", ref)
        end
    end
    table.sort(entries, function(a, b) return a.name < b.name end)
    return entries
end
