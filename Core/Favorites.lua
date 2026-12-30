local _, ns = ...

-- Guides the player has marked with a star. Those of other addons count for all characters,
-- own routes only for the one that has them.
---@class GFFavorites
local Favorites = {}
ns.Favorites = Favorites

---@param ref GFGuideRef
---@return table<string, boolean>
local function storeOf(ref)
    local saved = ns.Routes.Of(ref) and GuideFusionRoutes or GuideFusionDB
    saved.favorites = saved.favorites or {}
    return saved.favorites
end

---@param ref GFGuideRef
---@return string
local function keyOf(ref)
    return ref.sourceId .. ":" .. ref.id
end

---@param ref GFGuideRef
---@return boolean
function Favorites.Has(ref)
    return storeOf(ref)[keyOf(ref)] == true
end

---@param ref GFGuideRef
function Favorites.Toggle(ref)
    storeOf(ref)[keyOf(ref)] = not Favorites.Has(ref) or nil
end

---@param refs GFGuideRef[]
---@return GFGuideRef[]
function Favorites.Among(refs)
    ---@type GFGuideRef[]
    local found = {}
    for _, ref in ipairs(refs) do
        if Favorites.Has(ref) then
            found[#found + 1] = ref
        end
    end
    return found
end
