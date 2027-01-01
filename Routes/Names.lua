local _, ns = ...

-- Guides are written in English. QuestieDB knows most people, items and objects by their
-- English name and by the one in the language of the game, so names can be exchanged.
---@class GFNames
local Names = {}
ns.Names = Names

---@alias GFNamed "Npc"|"Item"|"Object"

---@type GFNamed[]
local ENTITIES = { "Npc", "Item", "Object" }
local INDEX_STEP = 200

---@type table<GFNamed, table<string, number>>  English name -> number
local index = {}
---@type "none"|"building"|"ready"
local state = "none"

--- Notes all English names once, in small steps.
local function build()
    state = "building"
    local entity, position = 1, 1
    local function step()
        for _ = 1, INDEX_STEP do
            local kind = ENTITIES[entity]
            if not kind then
                state = "ready"
                return
            end
            local read = ns.QuestData.Reader(kind)
            index[kind] = index[kind] or {}
            local id = read and read.GetAllIds()[position]
            if read and id then
                local name = read.GetRaw(id, "name")
                if name and not index[kind][name] then
                    index[kind][name] = id
                end
                position = position + 1
            else
                entity, position = entity + 1, 1
            end
        end
        C_Timer.After(0, step)
    end
    C_Timer.After(0, step)
end

--- The name in the language of the game. The first time all names have to be read, until then
--- and for everything unknown the answer is nil.
---@param name string
---@param only GFNamed|nil  looks only among these
---@return string|nil
function Names.Local(name, only)
    if GetLocale() == "enUS" or name == "" or not ns.QuestData.Reader("Npc") then
        return nil
    elseif state == "none" then
        build()
    end
    if state ~= "ready" then
        return nil
    end
    for _, kind in ipairs(ENTITIES) do
        local id = (not only or only == kind) and index[kind][name]
        local own = id and ns.QuestData.Get(kind, id, "name")
        if own then
            return own ~= name and own or nil
        end
    end
    return nil
end

---@class GFNamedThing
---@field kind GFNamed
---@field id number|nil
---@field name string|nil  in English, where the number is not known

---@alias GFThingsOf fun(step: table): GFNamedThing[]

local COLOURED = "(|c%x%x%x%x%x%x%x%x)([^|]+)(|r)"
local BRACKETED = "(|T[^|]+|t%s*%[)([^%]|]+)(%])" -- "[Ice Cold Milk]" behind its icon
-- "of" and "the" say nothing about whom a name means.
local WORD_LETTERS = 4

---@type table<string, table<table, GFThingsOf>>  name -> steps that use it
local usedIn = {}
---@type table<string, string>
local guessed = {}

--- Notes in which step the names of a text stand, for those nobody knows.
---@param text string
---@param step table
---@param thingsOf GFThingsOf  whom and what the step is about
function Names.Note(text, step, thingsOf)
    if GetLocale() == "enUS" then
        return
    end
    for _, pattern in ipairs({ COLOURED, BRACKETED }) do
        for _, name in text:gmatch(pattern) do
            usedIn[name] = usedIn[name] or setmetatable({}, { __mode = "k" })
            usedIn[name][step] = thingsOf
        end
    end
end

---@param text string
---@return table<string, boolean>
local function wordsOf(text)
    local words = {}
    for word in text:lower():gmatch("[%a\128-\255]+") do
        if #word >= WORD_LETTERS then
            words[word] = true
        end
    end
    return words
end

--- Guides translated by a machine have names such as "Jabbering Ghul", which exist in no language. A word that was left
--- in English tells whom of the step it means.
---@param name string
---@param only GFNamed|nil
---@return string|nil
local function guess(name, only)
    if guessed[name] or state ~= "ready" then
        return guessed[name]
    end
    local words = wordsOf(name)
    ---@type string|nil, number
    local best, most = nil, 0
    for step, thingsOf in pairs(usedIn[name] or {}) do
        for _, thing in ipairs(thingsOf(step)) do
            local read = thing.id and ns.QuestData.Reader(thing.kind)
            local english = read and read.GetRaw(thing.id, "name") or thing.name
            local own = read and ns.QuestData.Get(thing.kind, thing.id, "name") or english and Names.Local(english, thing.kind)
            if english and own and own ~= english and (not only or only == thing.kind) then
                if own == name then
                    return nil -- it is right already
                end
                local foreign, known, count = wordsOf(english), wordsOf(own), 0
                for word in pairs(words) do
                    count = count + (foreign[word] and not known[word] and 1 or 0)
                end
                if count > most then
                    best, most = own, count
                elseif count == most and own ~= best then
                    best = nil -- could be either
                end
            end
        end
    end
    guessed[name] = best
    return best
end

--- Exchanges the names a guide marks with a colour or as an item. "Tricksters" is found as "Trickster".
---@param text string
---@return string
function Names.Translate(text)
    if GetLocale() == "enUS" then
        return text
    end
    ---@param only GFNamed|nil
    local function exchange(only)
        return function(before, name, rest)
            local own = Names.Local(name, only) or name:sub(-1) == "s" and Names.Local(name:sub(1, -2), only) or guess(name, only)
            return own and before .. own .. rest or nil
        end
    end
    return (text:gsub(COLOURED, exchange()):gsub(BRACKETED, exchange("Item")))
end
