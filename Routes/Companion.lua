local _, ns = ...

local Wire, Party, Sync, Adapter = ns.Wire, ns.Party, ns.Sync, ns.RouteAdapter
local Trip, Journey, Settings = ns.Trip, ns.Journey, ns.Settings

-- Going along with somebody of the group whose guide leads elsewhere: arrow, maps and step window show
-- where they go, the own guide goes on unseen and takes over again once both are on the same way. Sent
-- are the place somebody goes to and numbers of quests, never a text of the guide.
---@class GFCompanion
---@field name string|nil           the member the player goes along with
---@field offer GFPartyMember|nil   somebody whose way is shorter than the player's own
local Companion = {}
ns.Companion = Companion

---@class GFMemberGoal
---@field wx number
---@field wy number
---@field instance number
---@field tasks GFSyncTask[]

local TICK_SECONDS, TELL_SECONDS = 1, 3
local MAX_TASKS = 5
-- Their way has to be this much shorter, and by so many yards, before it is worth a word.
local SHORTER, LEAST_YARDS = 0.75, 100
-- So many looks in a row have to agree. Guides jump around for a moment, for example at a login.
local LOOKS, GONE_LOOKS = 5, 30
-- Somebody who only walks around does not start a new search for the way each second.
local MOVED_YARDS = 40
local FARTHEST = 100000
---@type table<string, GFNodeKind>
local KINDS = { a = "accept", c = "complete", t = "turnin" }

---@type boolean, boolean
local isAuto, wasApart = false, false
-- Looks in a row at which they were on the same way, had the longer way, or were gone.
local together, farther, gone = 0, 0, 0
---@type string|nil, number
local candidate, seen = nil, 0
---@type table<string, boolean>  not now, until their guide leads the same way again
local declined = {}
---@type string|nil, number, number
local told, toldAt, toldNewcomers = nil, 0, 0

---@param name string|nil
---@return GFPartyMember|nil
local function memberNamed(name)
    for _, member in ipairs(name and Party.members or {}) do
        if member.name == name then
            return member
        end
    end
    return nil
end

--- The member the player goes along with.
---@return GFPartyMember|nil
function Companion.Member()
    return memberNamed(Companion.name)
end

--- Whether the guide of a member leads somewhere the player's own does not.
---@param member GFPartyMember
---@return boolean
local function isApart(member)
    if not (member.hasAddon and member.place) then
        return false
    end
    local found = Adapter.FindPlace(member.place)
    return not found or found.isMissing == true
end
Companion.IsApart = isApart

---------------------------------------------------------------------------------------------
-- Talking

---@return string
local function writeGoal()
    if not Settings.Get("partyShare") then
        return "-"
    elseif Companion.name then
        return "e;" .. Companion.name
    end
    local node = Trip.OwnGoal()
    if not (node and node.wx and node.instance) or node.mode == "hearth" or node.mode == "death" then
        return "-"
    end
    local tasks = {}
    for i, task in ipairs(Adapter.CurrentTasks()) do
        tasks[i] = i <= MAX_TASKS and task.kind .. task.id or nil
    end
    return ("%d;%d;%d;%s"):format(node.instance, math.floor(node.wx + 0.5), math.floor(node.wy + 0.5), table.concat(tasks, ","))
end

local function tell()
    if toldNewcomers ~= Party.newcomers then
        toldNewcomers, told = Party.newcomers, nil
    end
    local hasListener = false
    for _, member in ipairs(Party.members) do
        hasListener = hasListener or member.hasAddon
    end
    if not hasListener or told and GetTime() - toldAt < TELL_SECONDS then
        return
    end
    local text = writeGoal()
    if text ~= told and Wire.Send("T", text) then
        told, toldAt = text, GetTime()
    end
end

Wire.On("T", function(sender, text)
    local member = Party.MemberOf(sender)
    if not member then
        return
    end
    local instance, wx, wy, tasks = text:match("^(%d+);(%-?%d+);(%-?%d+);([act%d,]*)$")
    instance, wx, wy = tonumber(instance), tonumber(wx), tonumber(wy)
    member.goal, member.company = nil, text:match("^e;([^|%c]+)$")
    if instance and wx and wy and math.abs(wx) < FARTHEST and math.abs(wy) < FARTHEST then
        member.goal = { wx = wx, wy = wy, instance = instance, tasks = Sync.ReadTasks(tasks) }
    end
    Party.Changed()
end)

---------------------------------------------------------------------------------------------
-- Where to go

---@type GFNode|nil, GFMemberGoal|nil, string|nil
local node, nodeGoal, nodeName

--- Where a member goes, or else where they are.
---@param member GFPartyMember
---@return GFNode
local function nodeOf(member)
    local goal = member.goal
    if node and nodeName == member.name and goal and nodeGoal == goal then
        return node
    end
    local wx, wy, instance
    if goal then
        wx, wy, instance = goal.wx, goal.wy, goal.instance
    else
        wx, wy, instance = ns.World.Library():GetUnitWorldPosition(member.unit)
        wx, wy, instance = ns.Plain(wx), ns.Plain(wy), ns.Plain(instance)
        if type(wx) ~= "number" or type(wy) ~= "number" or not instance then
            wx, wy, instance = nil, nil, nil -- in an instance
        end
        if node and nodeName == member.name and not nodeGoal then
            local yards = wx and node.wx and Journey.Distance({ wx = wx, wy = wy, instance = instance }, node)
            if yards and yards < MOVED_YARDS or not wx and not node.wx then
                return node
            end
        end
    end
    local task = goal and goal.tasks[1]
    ---@type GFNode
    node = {
        wx = wx, wy = wy, instance = instance, mode = "walk", kind = task and KINDS[task.kind] or "target",
        title = task and Sync.TaskText(task) or member.name, step = 1, chapter = 1,
    }
    nodeGoal, nodeName = goal, member.name
    return node
end

---------------------------------------------------------------------------------------------
-- Beginning and end

---@param member GFPartyMember
---@return boolean
function Companion.CanStart(member)
    return member.company ~= Party.OwnName() and ns.Plain(UnitIsConnected(member.unit)) == true
end

---@param member GFPartyMember
---@param byItself boolean|nil  GuideFusion did it, not the player
---@return boolean
function Companion.Start(member, byItself)
    if not Companion.CanStart(member) then
        return false
    end
    Companion.name, Companion.offer = member.name, nil
    isAuto, wasApart = byItself == true, isApart(member)
    together, farther, gone, candidate, seen = 0, 0, 0, nil, 0
    declined[member.name] = nil
    Trip.SetTarget(nil)
    Trip.SetCompany(nodeOf(member))
    tell()
    Party.Changed()
    return true
end

function Companion.Stop()
    if Companion.name then
        Companion.name, node, nodeGoal, nodeName = nil, nil, nil, nil
        Trip.SetCompany(nil)
        tell()
        Party.Changed()
    end
end

--- The player wants to go the own way, also if the other one is shorter.
function Companion.Decline()
    local name = Companion.name or Companion.offer and Companion.offer.name
    if name then
        declined[name] = true
    end
    Companion.offer, candidate, seen = nil, nil, 0
    Companion.Stop()
end

--- How far it is to a member's goal and to the player's own.
---@param member GFPartyMember
---@param player GFPathPoint
---@return number|nil theirs
---@return number|nil own
local function yardsTo(member, player)
    local own = Trip.OwnGoal()
    return member.goal and Journey.Distance(player, member.goal), own and own.wx and Journey.Distance(player, own) or nil
end

---@param near number
---@param far number
---@return boolean
local function isShorter(near, far)
    return near <= far * SHORTER and far - near >= LEAST_YARDS
end

--- Looks after the one the player goes along with.
---@param member GFPartyMember
local function accompany(member)
    gone = ns.Plain(UnitIsConnected(member.unit)) and 0 or gone + 1
    if gone >= GONE_LOOKS then
        Companion.Stop()
        return
    end
    local own = Party.OwnName()
    if member.company == own and own and own > member.name then
        Companion.Stop() -- both began at the same moment: one of them has to lead
        return
    end
    together = wasApart and member.place and not isApart(member) and together + 1 or 0
    local player = isAuto and Trip.PlayerPoint()
    if player then
        local theirs, mine = yardsTo(member, player)
        farther = theirs and mine and isShorter(mine, theirs) and farther + 1 or 0
    end
    if together >= LOOKS or farther >= LOOKS then
        Companion.Stop()
        Settings.PlaySound("notice")
        return
    end
    Trip.SetCompany(nodeOf(member))
end

--- Whether it makes sense to propose something at the moment.
---@return boolean
local function isFree()
    local goal = Trip.OwnGoal()
    return Settings.Get("partyCompany") and Trip.IsWanted() and not Trip.target and not Trip.corpse and not ns.StepWindow.isSmall
        and #ns.Wait.members == 0 and not ns.Plain(UnitOnTaxi("player"))
        and not (goal and (goal.mode == "hearth" or goal.mode == "death"))
end

--- Finds somebody whose way is clearly shorter.
local function findOffer()
    local player = isFree() and Trip.PlayerPoint()
    ---@type GFPartyMember|nil, number
    local best, least = nil, math.huge
    for _, member in ipairs(Party.members) do
        local apart = isApart(member)
        if not apart and member.place then
            declined[member.name] = nil
        end
        if player and apart and member.goal and not declined[member.name] and Companion.CanStart(member) then
            local theirs, own = yardsTo(member, player)
            -- Once it is proposed, it stays as long as it is not wrong.
            local isKept = Companion.offer == member and theirs and (not own or theirs < own)
            if theirs and (isKept or not own or isShorter(theirs, own)) and theirs < least then
                best, least = member, theirs
            end
        end
    end
    if not best or best.name ~= candidate then
        candidate, seen = best and best.name, 0
    end
    seen = best and seen + 1 or 0
    Companion.offer = best and seen >= LOOKS and best or nil
    if Companion.offer and Settings.Get("partyCompanyAuto") and Companion.Start(Companion.offer, true) then
        Settings.PlaySound("notice")
    end
end

function Companion.Look()
    if Companion.name then
        local member = Companion.Member()
        if member then
            accompany(member)
        else
            Companion.Stop() -- left the group
        end
    end
    if not Companion.name then
        findOffer()
    end
    tell()
end

---------------------------------------------------------------------------------------------
-- What the step window shows

---@class GFStrip
---@field icon string  Media name
---@field text string
---@field action string  what a click does
---@field hint string
---@field onClick fun()
---@field onDecline fun()|nil  a right click

--- The strip above the step: the way back, or the proposal.
---@return GFStrip|nil
function Companion.Strip()
    local L, offer = ns.L, Companion.offer
    if Companion.Member() then
        return { icon = "people", text = L.COMPANY_ACTIVE, action = L.COMPANY_END, hint = L.COMPANY_ACTIVE_HINT, onClick = Companion.Decline }
    elseif offer then
        return {
            icon = "people", text = L.COMPANY_OFFER:format(offer.shown), action = L.COMPANY_GO, hint = L.COMPANY_OFFER_HINT,
            onClick = function() Companion.Start(offer) end, onDecline = Companion.Decline,
        }
    end
    return nil
end

--- What to do in place of the player's own step.
---@param state GFGuideState
---@return GFGuideState  the same one if the player goes the own way
function Companion.View(state)
    local member = Companion.Member()
    if not member then
        return state
    end
    local L = ns.L
    ---@type GFStepLine[]
    local lines = { { text = L.COMPANY_WITH:format(member.name), icon = "people" } }
    for i, task in ipairs(member.goal and member.goal.tasks or {}) do
        lines[#lines + 1] = i <= MAX_TASKS and { text = Sync.TaskText(task), sign = { kind = KINDS[task.kind] } } or nil
    end
    if not member.goal then
        lines[#lines + 1] = { text = L.COMPANY_POSITION, isHint = true }
    end
    return {
        name = state.name, step = state.step, total = state.total, following = {}, isCompany = true,
        steps = { { index = state.step, isMain = true, lines = lines } },
    }
end

local clock = 0
local ticker = CreateFrame("Frame")
ticker:SetScript("OnUpdate", function(_, elapsed)
    clock = clock + elapsed
    if clock >= TICK_SECONDS then
        clock = 0
        if #Party.members > 0 or Companion.name or Companion.offer then
            Companion.Look()
        end
    end
end)
