local _, ns = ...

-- Registry of guide sources. The rest of the addon only talks to this file.
---@class GFSources
---@field private list GFSource[]
local Sources = { list = {} }
ns.Sources = Sources

-- Safety net against guides that link to each other in a circle.
local MAX_CHAPTERS = 60

---@param source GFSource
function Sources.Register(source)
    table.insert(Sources.list, source)
end

---@param id string
---@return GFSource|nil
function Sources.Get(id)
    for _, source in ipairs(Sources.list) do
        if source.id == id then
            return source
        end
    end
    return nil
end

---@return GFSource[]
function Sources.Available()
    ---@type GFSource[]
    local available = {}
    for _, source in ipairs(Sources.list) do
        if source.IsAvailable() then
            available[#available + 1] = source
        end
    end
    return available
end

---@return GFGuideRef[]
function Sources.GetGuides()
    ---@type GFGuideRef[]
    local guides = {}
    for _, source in ipairs(Sources.Available()) do
        for _, ref in ipairs(source.GetGuides()) do
            guides[#guides + 1] = ref
        end
    end
    return guides
end

--- Guides that can be adapted or taken as a base for new ones.
---@return GFGuideRef[]
function Sources.GetAdaptable()
    ---@type GFGuideRef[]
    local guides = {}
    for _, ref in ipairs(Sources.GetGuides()) do
        if Sources.CanAdapt(ref) then
            guides[#guides + 1] = ref
        end
    end
    return guides
end

--- Guides whose steps a dynamic guide can take over.
---@return GFGuideRef[]
function Sources.GetBases()
    ---@type GFGuideRef[]
    local guides = {}
    for _, ref in ipairs(Sources.GetGuides()) do
        if ns.RouteAdapter.CanRead(ref) then
            guides[#guides + 1] = ref
        end
    end
    return guides
end

--- Names of the addons those guides come from.
---@return string[]
function Sources.BaseTitles()
    ---@type string[], table<string, boolean>
    local titles, seen = {}, {}
    for _, ref in ipairs(Sources.GetBases()) do
        if not seen[ref.sourceId] and not ns.Routes.Of(ref) then
            seen[ref.sourceId] = true
            titles[#titles + 1] = Sources.Get(ref.sourceId).title
        end
    end
    return titles
end

---@param ref GFGuideRef|nil
---@return boolean
function Sources.CanAdapt(ref)
    local source = ref and Sources.Get(ref.sourceId)
    return source ~= nil and not source.isFixed and not (ref and ref.isSide)
end

-- Several addons may have a guide open. The one started last leads, the others keep theirs.
-- While the game starts they all open their guides again, which says nothing.
local isSettled = false
---@type table<string, GFGuideRef|false>
local lastOpened = {}

local isRestPending = false
--- Nobody sees the guide of an addon that does not lead, so it is not to run on: it would only accept quests, warn and
--- propose for itself. A guide that was opened a moment ago is left alone until it is clear who leads.
local function restSoon()
    if isRestPending or not isSettled then
        return
    end
    isRestPending = true
    C_Timer.After(0, function()
        isRestPending = false
        local active = Sources.GetActive()
        for _, source in ipairs(active and Sources.Available() or {}) do
            local ref, last = nil, lastOpened[source.id]
            if source.Rest and active and source.id ~= active.sourceId then
                ref = source.GetActive()
            end
            if ref and last and last.id == ref.id then
                source.Rest()
            end
        end
    end)
end

---@param id string  of the source
function Sources.Lead(id)
    GuideFusionRoutes = GuideFusionRoutes or {}
    GuideFusionRoutes.lead = id
    restSoon()
end

--- The login is over: from now on another guide means that the player wants it.
function Sources.Settle()
    isSettled = true
    for _, source in ipairs(Sources.Available()) do
        Sources.Notice(source)
    end
end

--- Looks whether a source has opened another guide.
---@param source GFSource
function Sources.Notice(source)
    local ref = source.IsAvailable() and source.GetActive() or nil
    local last = lastOpened[source.id]
    if isSettled and ref and last ~= nil and not (last and last.id == ref.id) then
        -- An addon in the background goes on to its next guide by itself, which starts nothing.
        local next = last and source.GetNext(last)
        if not (next and next.id == ref.id) then
            Sources.Lead(source.id)
        end
    end
    if ref or not isSettled then
        lastOpened[source.id] = ref
    else
        lastOpened[source.id] = false -- nothing open: whatever comes next was started by the player
    end
    restSoon()
end

---@return GFGuideRef|nil
---@return number|nil step
function Sources.GetActive()
    local leader = GuideFusionRoutes and GuideFusionRoutes.lead and Sources.Get(GuideFusionRoutes.lead)
    if leader and leader.IsAvailable() then
        local ref, step = leader.GetActive()
        if ref then
            return ref, step
        end
    end
    for _, source in ipairs(Sources.Available()) do
        local ref, step = source.GetActive()
        if ref then
            return ref, step
        end
    end
    return nil, nil
end

--- The guide that can be started: a catalog first has to make it, all others are ready.
---@param ref GFGuideRef
---@return GFGuideRef|nil
---@return string|nil err
function Sources.Adopt(ref)
    local source = Sources.Get(ref.sourceId)
    if source and source.Adopt then
        return source.Adopt(ref)
    end
    return ref, nil
end

--- Starts a guide and lets it lead.
---@param wanted GFGuideRef
---@param isResumed boolean|nil  it is open already: goes on where it was left, even at the last step
---@return boolean
---@return string|nil err
function Sources.Activate(wanted, isResumed)
    local ref, problem = Sources.Adopt(wanted)
    if not ref then
        return false, problem
    end
    local source = Sources.Get(ref.sourceId)
    if not source then
        return false, ns.L.GUIDE_GONE
    end
    if source.Rewind and not isResumed and not InCombatLockdown() then
        source.Rewind(ref)
    end
    local ok, err = source.Activate(ref)
    if ok then
        Sources.Lead(source.id)
        ns.Trip.Refresh()
    end
    return ok, err
end

--- Why there is no guide to choose, and what helps.
---@return string
function Sources.EmptyHint()
    if #Sources.Available() == 0 then
        return ns.L.SOURCE_MISSING
    elseif not ns.Engine.IsActive() then
        return ns.L.NO_GUIDES
    end
    return ns.QuestData.IsAvailable() and ns.L.NO_GUIDES_YET or ns.L.BASE_MISSING
end

local loadToken = 0

--- Reads one chapter per frame, so long guide chains never freeze the game.
--- Starting a new load cancels the previous one.
---@param ref GFGuideRef
---@param wholeJourney boolean
---@param onProgress fun(chapter: number)
---@param onDone fun(chapters: GFChapter[], err: string|nil)
function Sources.LoadChapters(ref, wholeJourney, onProgress, onDone)
    loadToken = loadToken + 1
    local token = loadToken
    local source = Sources.Get(ref.sourceId)
    if not source then
        onDone({}, ref.name)
        return
    end

    ---@type GFChapter[]
    local chapters = {}
    ---@type table<string, boolean>
    local seen = {}

    ---@param current GFGuideRef
    local function readNext(current)
        if token ~= loadToken then
            return
        end
        seen[current.id] = true
        onProgress(#chapters + 1)
        local chapter, err = source.ReadChapter(current)
        if not chapter then
            onDone(chapters, err)
            return
        end
        chapters[#chapters + 1] = chapter

        local following = wholeJourney and #chapters < MAX_CHAPTERS and source.GetNext(current) or nil
        if following and not seen[following.id] then
            C_Timer.After(0, function() readNext(following) end)
        else
            onDone(chapters, nil)
        end
    end

    C_Timer.After(0, function() readNext(ref) end)
end
