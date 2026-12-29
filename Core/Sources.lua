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

---@return GFGuideRef|nil
---@return number|nil step
function Sources.GetActive()
    for _, source in ipairs(Sources.Available()) do
        local ref, step = source.GetActive()
        if ref then
            return ref, step
        end
    end
    return nil, nil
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
