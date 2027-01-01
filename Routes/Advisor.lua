local _, ns = ...

local Adapter, Sources, DungeonIndex, Progress = ns.RouteAdapter, ns.Sources, ns.DungeonIndex, ns.Progress

-- Finds the guides that are worth it for the character: by level and by what is done already.
---@class GFAdvisor
local Advisor = {}
ns.Advisor = Advisor

---@alias GFDungeonWish "any"|"yes"|"no"

---@class GFAdvice
---@field ref GFGuideRef        chapter to start with
---@field low number
---@field high number
---@field hasDungeons boolean
---@field done number|nil         finished quests, nil while unknown
---@field total number
---@field isEnding boolean          leads no further than the character already is

local MAX_CHAPTERS = 60

--- Level to which a guide and those after it lead.
---@param ref GFGuideRef
---@return number
function Advisor.Reach(ref)
    local seen, level = {}, 0
    local source = Sources.Get(ref.sourceId)
    ---@type GFGuideRef|nil
    local current = ref
    for _ = 1, MAX_CHAPTERS do
        if not current or seen[current.id] then
            break
        end
        seen[current.id] = true
        local _, top = Adapter.Levels(current)
        level = math.max(level, top or level)
        current = source and source.GetNext(current)
    end
    return level
end

-- A guide may begin this many levels above the character and still be worth a look.
local SOON = 2
-- A guide that is all but done weighs as much as one this many levels away.
local DONE_WEIGHT = 5
-- At its last level a guide still suits, but one that leads on comes before it.
local ENDING_WEIGHT = 2

--- Every guide whose levels suit the character. Own routes count as well.
---@param refs GFGuideRef[]
---@param level number
---@param wish GFDungeonWish|nil  "any" without
---@return GFAdvice[]
local function suiting(refs, level, wish)
    ---@type GFAdvice[]
    local found = {}
    for _, group in ipairs(DungeonIndex.Groups(refs)) do
        if not wish or wish == "any" or (wish == "yes") == group.hasDungeons then
            for _, ref in ipairs(group.refs) do
                local low, high, isMeasured = Adapter.Levels(ref)
                if not ref.isSide and low and high and low <= level + SOON and level <= high then
                    local done, total = Progress.Of(ref)
                    found[#found + 1] = {
                        ref = ref, low = low, high = high, hasDungeons = group.hasDungeons, done = done, total = total,
                        isEnding = level == high and low < high and not isMeasured,
                    }
                end
            end
        end
    end
    return found
end

--- Guides whose quests have to be counted before anything can be recommended.
---@param refs GFGuideRef[]
---@param level number
---@return GFGuideRef[]
function Advisor.Unread(refs, level)
    ---@type GFGuideRef[]
    local candidates = {}
    for _, advice in ipairs(suiting(refs, level)) do
        candidates[#candidates + 1] = advice.ref
    end
    return Progress.Pending(candidates)
end

--- What suits the character's level and is not (nearly) finished, the best first.
---@param refs GFGuideRef[]
---@param level number
---@param wish GFDungeonWish|nil
---@return GFAdvice[]
---@return number finished  guides left out because their quests are done
function Advisor.Recommend(refs, level, wish)
    local active = Sources.GetActive()
    ---@type GFAdvice[]
    local found = suiting(refs, level, wish)
    --- Levels between guide and character; quests done already count against a guide.
    ---@param advice GFAdvice
    ---@return number
    local function gapOf(advice)
        local gap = advice.low > level and (advice.low - level) * 2 or level - advice.low
        return gap + (advice.isEnding and ENDING_WEIGHT or 0) + (advice.done or 0) / math.max(1, advice.total) * DONE_WEIGHT
    end
    table.sort(found, function(a, b)
        local gapA, gapB = gapOf(a), gapOf(b)
        if gapA ~= gapB then
            return gapA < gapB
        elseif a.high ~= b.high then
            return a.high > b.high
        end
        local isOwnA, isOwnB = active ~= nil and a.ref.group == active.group, active ~= nil and b.ref.group == active.group
        if isOwnA ~= isOwnB then
            return isOwnA
        end
        return a.ref.id < b.ref.id
    end)
    -- Several series hold chapters of the same name. One of each is enough, best of the
    -- series that is running, and the running chapter needs no recommendation.
    ---@type GFAdvice[]
    local distinct, finished = {}, 0
    ---@type table<string, boolean>
    local isKnown = { [active and active.name or ""] = true }
    for _, advice in ipairs(found) do
        if not isKnown[advice.ref.name] then
            isKnown[advice.ref.name] = true
            local source = Sources.Get(advice.ref.sourceId)
            -- What a catalog offers holds only what is left to do.
            local isEmpty = source ~= nil and source.isCatalog and advice.done ~= nil and advice.total == 0
            if isEmpty or Progress.IsFinished(advice.done, advice.total) or Progress.HasEnded(advice.ref) then
                finished = finished + 1
            else
                distinct[#distinct + 1] = advice
            end
        end
    end
    return distinct, finished
end
