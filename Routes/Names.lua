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
---@return string|nil
function Names.Local(name)
    if GetLocale() == "enUS" or name == "" or not ns.QuestData.Reader("Npc") then
        return nil
    elseif state == "none" then
        build()
    end
    if state ~= "ready" then
        return nil
    end
    for _, kind in ipairs(ENTITIES) do
        local id = index[kind][name]
        local own = id and ns.QuestData.Get(kind, id, "name")
        if own then
            return own ~= name and own or nil
        end
    end
    return nil
end

--- Exchanges the names a guide marks with a colour. "Tricksters" is found as "Trickster".
---@param text string
---@return string
function Names.Translate(text)
    if GetLocale() == "enUS" then
        return text
    end
    return (text:gsub("(|c%x%x%x%x%x%x%x%x)([^|]+)(|r)", function(color, name, rest)
        local own = Names.Local(name) or name:sub(-1) == "s" and Names.Local(name:sub(1, -2))
        return own and color .. own .. rest or nil
    end))
end
