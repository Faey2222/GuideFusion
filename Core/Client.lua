local addonName, ns = ...

---@type string  as in the TOC
ns.VERSION = C_AddOns.GetAddOnMetadata(addonName, "Version") or "?"

--- In some situations, for example in combat, the client hands out "secret" values that
--- addons may display but not compare or calculate with. Those count as unknown here.
---@generic T
---@param value T
---@return T|nil
function ns.Plain(value)
    if issecretvalue and issecretvalue(value) then
        return nil
    end
    return value
end
