local _, ns = ...

local Wire, Party, Adapter = ns.Wire, ns.Party, ns.RouteAdapter
local QuestData, Settings = ns.QuestData, ns.Settings

-- One player shows the group the step they are at. Everyone's own GuideFusion then checks what
-- they still lack for it and tells the others. Sent are the sign of the guide, the number of
-- the step and numbers of quests, never a text of the guide.
---@class GFSync
---@field leader string|nil       name of the member whose step counts
---@field isLeader boolean        the player is the one
---@field place GFPlaceInGuide|nil of the leader
---@field tasks GFSyncTask[]      what the step asks for
---@field problems string[]       what the player lacks
local Sync = { isLeader = false, tasks = {}, problems = {} }
ns.Sync = Sync

---@class GFSyncTask
---@field kind "a"|"c"|"t"  accept, complete, turn in
---@field id number

local TICK_SECONDS = 1
local MAX_TASKS, MAX_PROBLEMS, MAX_DEPTH = 15, 5, 12

---@type string|nil, string|nil, number
local toldStep, toldProblems, toldNewcomers = nil, nil, 0
---@type GFOutline|nil  as last sent
local toldOutline

-- A reload does not end leading. Whoever took over meanwhile tells so within a few seconds and keeps it.
local RESUME_SECONDS, GIVE_UP_SECONDS = 8, 90
---@type number|nil, number|nil  GetTime() of the reload, and when the group was there again
local resumeFrom, groupSince

--- Whether to go on leading after a reload.
---@param isLeading boolean
local function remember(isLeading)
    resumeFrom, groupSince = nil, nil
    if GuideFusionRoutes then
        GuideFusionRoutes.leads = isLeading or nil
    end
end

local function clear()
    remember(false)
    Sync.leader, Sync.isLeader, Sync.place, Sync.tasks, Sync.problems = nil, false, nil, {}, {}
    toldStep, toldProblems, toldOutline = nil, nil, nil
    for _, member in ipairs(Party.members) do
        member.problems = nil
    end
end

---------------------------------------------------------------------------------------------
-- What somebody lacks: a letter, the quest it is about, and a second number
-- q accept it, r finish its tasks, l<level> too low for it, p<other> another one comes first,
-- x never possible for this character

--- What keeps the character from taking a quest.
---@param id number
---@param facts GFFacts
---@param depth number
---@return string|nil  nil: nothing
---@return number|nil first  the quest to begin with
local function obstacle(id, facts, depth)
    if not QuestData.IsAvailable() then
        return nil, nil
    elseif not QuestData.IsForPlayer(id) then
        return "x" .. id, nil
    end
    for _, group in ipairs(depth < MAX_DEPTH and QuestData.Prerequisites(id) or {}) do
        local isMet = false
        ---@type number|nil
        local wanted
        for _, needed in ipairs(group) do
            isMet = isMet or facts.IsDone(needed)
            wanted = wanted or QuestData.IsForPlayer(needed) and needed or nil
        end
        if not isMet and wanted then
            local problem, first = nil, nil
            if not facts.IsOnQuest(wanted) then
                problem, first = obstacle(wanted, facts, depth + 1)
            end
            if problem and problem:sub(1, 1) ~= "p" then
                return problem, nil
            end
            first = first or wanted
            return "p" .. id .. "." .. first, first
        end
    end
    local level = QuestData.RequiredLevel(id)
    if level > UnitLevel("player") then
        return "l" .. id .. "." .. level, nil
    end
    return nil, nil
end

--- What the character still has to do before they can take part in a step.
---@param tasks GFSyncTask[]
---@return string[]
function Sync.Check(tasks)
    local facts = Adapter.Facts()
    ---@type table<number, boolean>, string[], table<string, boolean>
    local isTaken, problems, isListed = {}, {}, {}
    for _, task in ipairs(tasks) do
        isTaken[task.id] = isTaken[task.id] or task.kind == "a"
    end
    for _, task in ipairs(tasks) do
        local id = task.id
        ---@type string|nil
        local problem
        if not facts.IsDone(id) then
            if not facts.IsOnQuest(id) then
                problem = obstacle(id, facts, 0) or not isTaken[id] and "q" .. id or nil
            elseif task.kind == "t" and not facts.IsReady(id) then
                problem = "r" .. id
            end
        end
        if problem and not isListed[problem] and #problems < MAX_PROBLEMS then
            isListed[problem] = true
            problems[#problems + 1] = problem
        end
    end
    return problems
end

---@param id number
---@return string
local function nameOf(id)
    return QuestData.Name(id) or ("Quest %d"):format(id)
end

---@param problem string
---@return string kind
---@return number id
---@return number extra
local function split(problem)
    local kind, id, extra = problem:match("^(%l)(%d+)%.?(%d*)$")
    return kind, tonumber(id) or 0, tonumber(extra) or 0
end

--- "Accept: The Lost Pages"
---@param problem string
---@return string
function Sync.Describe(problem)
    local L = ns.L
    local kind, id, extra = split(problem)
    if kind == "l" then
        return L.SYNC_LEVEL:format(extra, nameOf(id))
    elseif kind == "p" then
        return L.SYNC_FIRST:format(nameOf(extra))
    end
    return (kind == "r" and L.SYNC_FINISH or kind == "x" and L.SYNC_NEVER or L.SYNC_ACCEPT):format(nameOf(id))
end

--- "Accept: The Lost Pages"
---@param task GFSyncTask
---@return string
function Sync.TaskText(task)
    local L = ns.L
    return (task.kind == "a" and L.SYNC_ACCEPT or task.kind == "c" and L.SYNC_FINISH or L.SYNC_TURNIN):format(nameOf(task.id))
end

--- Where to go because of it: the one who gives the quest.
---@param problem string
---@return GFNode|nil
function Sync.TargetOf(problem)
    local kind, id, extra = split(problem)
    local quest = kind == "q" and id or kind == "p" and extra or nil
    if not quest or Adapter.Facts().IsOnQuest(quest) then
        return nil
    end
    local place = QuestData.Start(quest)
    return place and place.map and ns.Geo.NewTarget(place.map, place.x / 100, place.y / 100, place.name) or nil
end

---@type table<number, boolean>  quest -> the game lets the player share it
local shareable = {}
---@type table<number, number>  quest -> when it was shared
local sharedAt = {}
local SHARE_SECONDS = 10

---@param id number
---@return boolean
local function isShareable(id)
    if shareable[id] == nil then
        local log = C_QuestLog
        local canShare = log.IsPushableQuest and ns.Plain(log.IsPushableQuest(id)) and true or false
        if not canShare and GetQuestLogPushable and log.GetSelectedQuest then
            -- For some quests only the question the quest log itself asks gives the right answer.
            local selected = log.GetSelectedQuest()
            log.SetSelectedQuest(id)
            canShare = ns.Plain(GetQuestLogPushable()) and true or false
            log.SetSelectedQuest(selected or 0)
        end
        shareable[id] = canShare
    end
    return shareable[id]
end

--- The quest somebody lacks, if the player can hand it over.
---@param problem string
---@return number|nil
function Sync.Shareable(problem)
    local kind, id, extra = split(problem)
    local quest = kind == "q" and id or kind == "p" and extra or nil
    if not quest or not (QuestLogPushQuest and C_QuestLog and C_QuestLog.SetSelectedQuest) or not Adapter.Facts().IsOnQuest(quest) then
        if quest then
            shareable[quest] = nil
        end
        return nil
    end
    return isShareable(quest) and quest or nil
end

--- Whether the others were asked a moment ago.
---@param id number
---@return boolean
function Sync.IsShared(id)
    return sharedAt[id] ~= nil and GetTime() - sharedAt[id] < SHARE_SECONDS
end

--- Offers a quest to the group. The game asks the others and tells the player what they said.
---@param id number
function Sync.Share(id)
    if not Sync.IsShared(id) then
        C_QuestLog.SetSelectedQuest(id)
        QuestLogPushQuest()
        sharedAt[id] = GetTime()
    end
end

---------------------------------------------------------------------------------------------
-- The same guide is not the same for everybody: class, race and what is done already decide

---@class GFDifference
---@field theirs number[]  quests only the other one has in the guide
---@field mine number[]
---@field isLength boolean the quests are the same, but some steps without any are not

--- Tells the others which quests the player's guide has, if it is the shared one.
local function tellOutline()
    local own = Adapter.Outline()
    if own and own ~= toldOutline and Sync.place and own.guide == Sync.place.guide and (Sync.isLeader or Settings.Get("partyShare"))
        and Wire.Send("D", Wire.Pack(("%s;%d;%s"):format(own.guide, own.steps, Party.WriteIds(own.quests)))) then
        toldOutline = own
    end
end

Wire.On("D", function(sender, text)
    local member = Party.MemberOf(sender)
    local guide, steps, quests = (member and Wire.Unpack(text) or ""):match("^(R?%x+);(%d+);([%d,]*)$")
    if member and guide then
        member.outline = { guide = guide, steps = tonumber(steps), quests = Party.ReadIds(quests) }
        Party.Changed()
    end
end)

--- How the guide of a member differs from the player's own.
---@param member GFPartyMember
---@return GFDifference|nil  nil if it does not, or while that is unknown
function Sync.Difference(member)
    local own, other = Adapter.Outline(), member.outline
    if not (own and other) or own.guide ~= other.guide then
        return nil
    end
    ---@type GFDifference
    local difference = { theirs = {}, mine = {}, isLength = false }
    ---@type table<number, boolean>
    local has = {}
    for _, id in ipairs(own.quests) do
        has[id] = true
        if not other.quests[id] then
            table.insert(difference.mine, id)
        end
    end
    for id in pairs(other.quests) do
        if not has[id] then
            table.insert(difference.theirs, id)
        end
    end
    table.sort(difference.theirs)
    -- Routes made by GuideFusion join and leave out steps, so their number says nothing.
    difference.isLength = own.guide:sub(1, 1) ~= "R" and own.steps ~= other.steps and #difference.mine + #difference.theirs == 0
    return (difference.isLength or #difference.mine + #difference.theirs > 0) and difference or nil
end

--- Why a quest is only in the guide of one of them, as far as that can be told.
---@param id number
---@param member GFPartyMember|nil  who lacks it, nil: the player
---@return string|nil
function Sync.ReasonOf(id, member)
    if not QuestData.IsAvailable() then
        return nil
    elseif member then
        return not QuestData.Suits(id, member.classId, member.raceId) and ns.L.DIFF_CLASS or nil
    end
    return not QuestData.IsForPlayer(id) and ns.L.DIFF_CLASS or Adapter.Facts().IsDone(id) and ns.L.DIFF_DONE or nil
end

--- Whether the shared step is about quests that are not in the guide of a member at all.
---@param member GFPartyMember
---@return boolean
function Sync.LacksStep(member)
    local other = member.outline
    if not (other and Sync.place) or other.guide ~= Sync.place.guide or #Sync.tasks == 0 then
        return false
    end
    for _, task in ipairs(Sync.tasks) do
        if other.quests[task.id] then
            return false
        end
    end
    return true
end

--- Name of a quest, or its number.
Sync.QuestName = nameOf

---------------------------------------------------------------------------------------------
-- Talking

--- Shows the group the player's own step from now on.
---@return boolean
function Sync.Start()
    if not Wire.IsOpen() or not Adapter.Place() then
        return false
    end
    clear()
    Sync.isLeader = true
    remember(true)
    Sync.Tell()
    Party.Changed()
    return true
end

function Sync.Stop()
    if Sync.isLeader then
        Wire.Send("G", "-")
    end
    clear()
    Party.Changed()
end

---@param text string
---@return GFSyncTask[]
local function readTasks(text)
    ---@type GFSyncTask[]
    local tasks = {}
    for kind, id in text:gmatch("([act])(%d+)") do
        if #tasks < MAX_TASKS then
            tasks[#tasks + 1] = { kind = kind, id = tonumber(id) }
        end
    end
    return tasks
end

Sync.ReadTasks = readTasks

--- Tells what changed: the step of the leader, and what the player lacks for it.
function Sync.Tell()
    if toldNewcomers ~= Party.newcomers then
        toldNewcomers, toldStep, toldProblems, toldOutline = Party.newcomers, nil, nil, nil
    end
    if Sync.isLeader then
        local place = Adapter.Place()
        if place then
            Sync.place, Sync.tasks = place, Adapter.CurrentTasks()
            local tasks = {}
            for i = 1, math.min(MAX_TASKS, #Sync.tasks) do
                tasks[i] = Sync.tasks[i].kind .. Sync.tasks[i].id
            end
            local text = ("%s;%d;%d;%s;%d;%d;%s"):format(place.guide, place.chapter, place.line, place.mark, place.step,
                place.total, table.concat(tasks, ","))
            if text ~= toldStep and Wire.Send("G", text) then
                toldStep = text
                Party.Changed()
            end
        end
    elseif not Sync.leader then
        return
    end
    tellOutline()
    local problems = Sync.Check(Sync.tasks)
    local text = #problems > 0 and table.concat(problems, ",") or "-"
    if text ~= toldProblems then
        Sync.problems = problems
        Party.Changed()
        -- Kept to oneself if the progress is not shared, the own window still shows it.
        if not Settings.Get("partyShare") or Wire.Send("N", text) then
            toldProblems = text
        end
    end
end

Wire.On("G", function(sender, text)
    local member = Party.MemberOf(sender)
    if not member then
        return
    end
    local guide, chapter, line, mark, step, total, tasks =
        text:match("^(R?%x*);(%d+);(%-?%d+);([%w%+_]*);(%d+);(%d+);([act%d,]*)$")
    if not guide then
        if text == "-" and Sync.leader == member.name then
            clear()
            Party.Changed()
        end
        return
    end
    if Sync.leader ~= member.name then
        clear() -- whoever began last leads
        Sync.leader = member.name
        Settings.PlaySound("notice")
    end
    Sync.place = {
        guide = guide, chapter = tonumber(chapter), line = tonumber(line), mark = mark, step = tonumber(step), total = tonumber(total),
    }
    Sync.tasks = readTasks(tasks)
    for _, each in ipairs(Party.members) do
        each.problems = each ~= member and each.problems or nil
    end
    toldProblems = nil
    Sync.Tell()
    Party.Changed()
end)

Wire.On("N", function(sender, text)
    local member = Party.MemberOf(sender)
    if member then
        member.problems = {}
        for problem in text:gmatch("[^,]+") do
            if problem:find("^[qrlpx]%d+%.?%d*$") and #member.problems < MAX_PROBLEMS then
                table.insert(member.problems, problem)
            end
        end
        Party.Changed()
    end
end)

---------------------------------------------------------------------------------------------
-- Going there

--- The player's own copy of the guide the leader follows.
---@return GFGuideRef|nil
function Sync.GuideRef()
    local place = Sync.leader and Sync.place
    if not place or place.guide == "" then
        return nil
    end
    return Adapter.RefOfPlace(place)
end

--- Opens the leader's guide in a tab, if it is not open yet, and goes to their step.
---@return boolean
---@return string|nil err
function Sync.Follow()
    local ref = Sync.GuideRef()
    if not ref then
        return false, ns.L.PARTY_NEEDS_GUIDES
    elseif InCombatLockdown() then
        return false, ns.L.IN_COMBAT
    end
    local ok, err = true, nil
    if not Adapter.FindPlace(Sync.place) then
        ok, err = ns.Tabs.Open(ref)
    end
    if not ok then
        return false, err
    end
    local found = Adapter.FindPlace(Sync.place)
    if found and found.isMissing then
        return false, ns.L.SYNC_NO_STEP
    end
    if not Adapter.GoTo(Sync.place) then
        return false, ns.L.SYNC_STEP_CLOSED
    end
    return true, nil
end

Party.OnChange(function()
    if Sync.leader then
        for _, member in ipairs(Party.members) do
            if member.name == Sync.leader then
                return
            end
        end
        clear() -- left the group
    elseif Sync.isLeader and #Party.members == 0 then
        clear()
    end
end)

--- After a reload the player leads again if they did before, after a new login they do not.
---@param isReload boolean
function Sync.Begin(isReload)
    if isReload and GuideFusionRoutes and GuideFusionRoutes.leads then
        resumeFrom, groupSince = GetTime(), nil
    else
        remember(false)
    end
end

--- Goes on leading once group and guide are there.
function Sync.Resume()
    local now = GetTime()
    if not resumeFrom then
        return
    elseif now - resumeFrom > GIVE_UP_SECONDS then
        remember(false)
        return
    end
    groupSince = #Party.members > 0 and (groupSince or now) or nil
    if groupSince and now - groupSince >= RESUME_SECONDS then
        Sync.Start() -- tried again if the guide is not there yet
    end
end

local clock = 0
local ticker = CreateFrame("Frame")
ticker:RegisterEvent("PLAYER_ENTERING_WORLD")
ticker:SetScript("OnEvent", function(_, _, isLogin, isReload)
    if isLogin or isReload then -- neither is an ordinary loading screen
        Sync.Begin(isReload == true)
    end
end)
ticker:SetScript("OnUpdate", function(_, elapsed)
    clock = clock + elapsed
    if clock >= TICK_SECONDS then
        clock = 0
        if Sync.isLeader or Sync.leader then
            Sync.Tell()
        else
            Sync.Resume()
        end
    end
end)
