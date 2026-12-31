local _, ns = ...

-- What the player has gained since logging in, for the group to see. A reload does not end the session.
---@class GFSession
local Session = {}
ns.Session = Session

--- Exact numbers about somebody's experience. Those about the session are missing if they did not tell them.
---@class GFFigures
---@field xp number
---@field needed number
---@field rested number
---@field seconds number|nil  how long the session lasted when it was told
---@field gained number|nil
---@field at number           GetTime() when it was told

---@type { xp: number, needed: number }|nil  as last seen
local last

---@return number|nil xp
---@return number|nil needed
local function read()
    local xp, needed = ns.Plain(UnitXP("player")), ns.Plain(UnitXPMax("player"))
    if type(xp) ~= "number" or type(needed) ~= "number" or needed <= 0 then
        return nil, nil
    end
    return xp, needed
end

---@param isLogin boolean
function Session.Begin(isLogin)
    GuideFusionRoutes = GuideFusionRoutes or {}
    if isLogin or type(GuideFusionRoutes.session) ~= "table" then
        GuideFusionRoutes.session = { start = time(), gained = 0 }
    end
    local xp, needed = read()
    last = xp and needed and { xp = xp, needed = needed } or nil
end

function Session.Count()
    local session = GuideFusionRoutes and GuideFusionRoutes.session
    local xp, needed = read()
    if not session or not xp or not needed then
        return
    end
    if last then
        -- Less than before means a new level: the rest of the old one counts as well.
        session.gained = session.gained + xp - last.xp + (xp < last.xp and last.needed or 0)
    end
    last = { xp = xp, needed = needed }
end

--- The player's own figures.
---@return GFFigures|nil
function Session.Figures()
    local xp, needed = read()
    if not xp or not needed then
        return nil
    end
    local session = GuideFusionRoutes and GuideFusionRoutes.session
    return {
        xp = xp, needed = needed, rested = ns.Plain(GetXPExhaustion()) or 0, at = GetTime(),
        seconds = session and math.max(0, time() - session.start) or nil, gained = session and session.gained or nil,
    }
end

local events = CreateFrame("Frame")
events:RegisterEvent("PLAYER_ENTERING_WORLD")
events:RegisterEvent("PLAYER_XP_UPDATE")
events:SetScript("OnEvent", function(_, event, isLogin)
    if event == "PLAYER_ENTERING_WORLD" then
        Session.Begin(isLogin == true)
    else
        Session.Count()
    end
end)
