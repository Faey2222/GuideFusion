local _, ns = ...

local Party, Sync, Adapter, Settings = ns.Party, ns.Sync, ns.RouteAdapter, ns.Settings

-- While a guide is synchronised, whoever is done with a step waits for the others. The guide
-- addon goes on unseen: what waits is the way on the maps and the arrow, which lead back to
-- the place where the slowest one still has something to do.
---@class GFWait
---@field members GFPartyMember[]  those the player waits for, the slowest first
local Wait = { members = {} }
ns.Wait = Wait

local TICK_SECONDS = 1

-- Where the player was at the last look, and what there was to do.
---@type GFPlaceInGuide|nil, boolean
local last, hadTasks = nil, false
---@type GFPlaceInGuide|nil  the last step with tasks the player has left behind
local finished
---@type GFPlaceInGuide|nil  the player does not want to wait for this one
local skipped
---@type number|nil
local step

---@param a GFPlaceInGuide
---@param b GFPlaceInGuide
---@return boolean
local function isSame(a, b)
    return a.guide == b.guide and a.chapter == b.chapter and a.line == b.line and a.mark == b.mark and a.step == b.step
end

--- Members who can still catch up: those with a task they can never do are not waited for, nor those
--- who go along with somebody and leave their own guide alone.
---@param member GFPartyMember
---@return boolean
local function isAwaited(member)
    if not (member.hasAddon and member.place) or member.company or not ns.Plain(UnitIsConnected(member.unit)) then
        return false
    end
    for _, problem in ipairs(member.problems or {}) do
        if problem:sub(1, 1) == "x" then
            return false
        end
    end
    return true
end

--- Notes when the player leaves a step.
local function follow()
    local place = Adapter.Place()
    if not place or place.guide == "" then
        last, finished = nil, nil
        return
    end
    if last and last.guide ~= place.guide then
        finished = nil
    elseif last and not isSame(last, place) then
        local before = Adapter.FindPlace(last)
        if before and before.ahead > 0 then
            finished = nil -- went back
        elseif hadTasks then
            finished = last
        end
    end
    last, hadTasks = place, #Adapter.CurrentTasks() > 0
end

--- Finds out whom to wait for.
function Wait.Look()
    ---@type { member: GFPartyMember, found: GFFoundPlace }[]
    local slow = {}
    if (Sync.isLeader or Sync.leader) and Settings.Get("partyWait") then
        follow()
        local mark = finished and not (skipped and isSame(skipped, finished)) and Adapter.FindPlace(finished)
        for _, member in ipairs(mark and mark.ahead < 0 and Party.members or {}) do
            local found = isAwaited(member) and Adapter.FindPlace(member.place)
            if found and found.ahead <= mark.ahead then
                slow[#slow + 1] = { member = member, found = found }
            end
        end
        table.sort(slow, function(a, b)
            if a.found.ahead ~= b.found.ahead then
                return a.found.ahead < b.found.ahead
            end
            return a.member.name < b.member.name
        end)
    else
        last, finished, skipped = nil, nil, nil
    end
    local wasWaiting, before = #Wait.members > 0, step
    Wait.members = {}
    for i, each in ipairs(slow) do
        Wait.members[i] = each.member
    end
    step = slow[1] and Adapter.StepOf(slow[1].found) or nil
    if wasWaiting and #slow == 0 and finished and not (skipped and isSame(skipped, finished)) then
        Settings.PlaySound("notice")
    end
    if before ~= step then
        ns.Trip.Refresh()
    end
end

--- The step the way leads to while the player waits.
---@return number|nil
function Wait.Step()
    return step
end

--- "Waiting for Tom (3/10)"
---@return string|nil  nil: nobody to wait for
function Wait.Text()
    local first = Wait.members[1]
    if not first then
        return nil
    end
    local name = first.shown
    if #Wait.members > 1 then
        name = ("%s +%d"):format(name, #Wait.members - 1)
    end
    local text = ns.L.WAIT_FOR:format(name)
    if first.need and first.need > 0 then
        return ("%s (%d/%d)"):format(text, first.have, first.need)
    end
    return text
end

--- Goes on without the others, until the next step is done.
function Wait.Skip()
    skipped = finished
    Wait.Look()
end

local clock = 0
local ticker = CreateFrame("Frame")
ticker:SetScript("OnUpdate", function(_, elapsed)
    clock = clock + elapsed
    if clock >= TICK_SECONDS then
        clock = 0
        Wait.Look()
    end
end)
