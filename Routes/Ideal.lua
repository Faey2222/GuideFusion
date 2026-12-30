local _, ns = ...

local L, Adapter, Sources, QuestData = ns.L, ns.RouteAdapter, ns.Sources, ns.QuestData
local Routes, Composer, QuestPool, DungeonIndex, Lore = ns.Routes, ns.Composer, ns.QuestPool, ns.DungeonIndex, ns.Lore
local Recipe = ns.Recipe

-- Makes a whole guide for the character as it is now, without picking one first. Finished
-- guides are used as far as they lead; everything between and behind them is composed out of
-- the quest data. The result is an own route like any other.
---@class GFIdeal
local Ideal = {}
ns.Ideal = Ideal

---@class GFIdealWish
---@field target number
---@field dungeons table<string, boolean>  short names of those to visit, empty without
---@field guides boolean  use finished guides where there are some
---@field groupQuests boolean|nil  also quests that are too hard alone
---@field isParty boolean|nil      the quests are done together with others
---@field skipCollect boolean|nil  no quests that ask for many things from enemies
---@field team GFTeam|nil          the guide is made for everyone in the group

-- Usual levels, and the side in whose area a dungeon lies if the other one rarely goes there.
---@type { tag: string, low: number, high: number, side: "Alliance"|"Horde"|nil }[]
local DUNGEONS = {
    { tag = "RFC", low = 13, high = 18, side = "Horde" }, { tag = "WC", low = 17, high = 24, side = "Horde" },
    { tag = "DM", low = 17, high = 26, side = "Alliance" }, { tag = "SFK", low = 22, high = 30, side = "Horde" },
    { tag = "BFD", low = 24, high = 32 }, { tag = "STOCKS", low = 24, high = 32, side = "Alliance" },
    { tag = "RFK", low = 29, high = 38, side = "Horde" }, { tag = "GNOMER", low = 29, high = 38, side = "Alliance" },
    { tag = "SM", low = 30, high = 45 }, { tag = "RFD", low = 37, high = 46 }, { tag = "ULDA", low = 41, high = 51 },
    { tag = "ZF", low = 44, high = 54 }, { tag = "MARA", low = 46, high = 55 }, { tag = "ST", low = 50, high = 56 },
    { tag = "BRD", low = 52, high = 60 }, { tag = "LBRS", low = 55, high = 60 }, { tag = "DME", low = 55, high = 60 },
    { tag = "SCHOLO", low = 58, high = 60 }, { tag = "STRAT", low = 58, high = 60 },
}

---@class GFDungeonOffer
---@field tag string
---@field name string
---@field low number
---@field high number
---@field isUsual boolean  for the character's faction

--- Dungeons between two levels that a guide can really be given: there are quests for the
--- character, or a loaded guide leads there.
---@param level number
---@param target number
---@return GFDungeonOffer[]
function Ideal.Dungeons(level, target)
    ---@type table<string, boolean>
    local known = {}
    for _, dungeon in ipairs(QuestData.Dungeons()) do
        known[dungeon.tag] = true
    end
    for _, entry in ipairs(DungeonIndex.Dungeons(Sources.GetBases())) do
        known[entry.name] = true
    end
    local side = UnitFactionGroup("player")
    ---@type GFDungeonOffer[]
    local offers = {}
    for _, dungeon in ipairs(DUNGEONS) do
        local name = Adapter.DungeonName(dungeon.tag)
        if dungeon.high > level and (dungeon.low + dungeon.high) / 2 <= target and (known[dungeon.tag] or known[name]) then
            offers[#offers + 1] = {
                tag = dungeon.tag, name = name, low = dungeon.low, high = dungeon.high,
                isUsual = dungeon.side == nil or dungeon.side == side,
            }
        end
    end
    return offers
end

---@class GFGuideChoice
---@field ref GFGuideRef
---@field low number
---@field high number
---@field hasDungeons boolean
---@field cost number|nil       of beginning with it, nil if another one has to come first

local FRAME_MILLISECONDS = 9
local USUAL_PARTY, MAX_PARTY = 3, 5
-- Weights for comparing chains of guides, in levels.
local GAP, OVERLAP, OTHER_SERIES, SAME_SERIES, DONE, SPECIAL = 1.5, 0.4, 2, 0.5, 6, 5
local RUNNING, WITHOUT_DUNGEONS = -1.5, 1
-- In the first levels every race has a zone of its own.
local HOME_LEVEL, HOME_YARDS, STRANGE_ZONE = 13, 4500, 8
-- A smaller gap between two guides closes by itself.
local SMALL_GAP = 1

--- Whether a guide only leads into dungeons that are wanted.
---@param info GFDungeonInfo|nil
---@param wish GFIdealWish
---@return boolean
local function visitsWanted(info, wish)
    if not info or #info.visited == 0 then
        return true
    elseif not next(wish.dungeons) then
        return false
    end
    ---@type table<string, boolean>
    local unwanted = {}
    for _, dungeon in ipairs(DUNGEONS) do
        unwanted[Adapter.DungeonName(dungeon.tag)] = not wish.dungeons[dungeon.tag]
    end
    for _, name in ipairs(info.visited) do
        if unwanted[name] then
            return false
        end
    end
    return true
end

--- Whether a guide can be used for a wish. One that marks its dungeon steps always can: the
--- steps that are not wanted are left out.
---@param ref GFGuideRef
---@param wish GFIdealWish
---@return boolean
local function isFitting(ref, wish)
    return (Adapter.MarksDungeons(ref) or visitsWanted(DungeonIndex.Get(ref), wish)) and (not wish.team or wish.team.Allows(ref))
end

--- Guides with levels in their name that reach beyond the character's level.
---@param level number
---@param wish GFIdealWish
---@return GFGuideChoice[]  sorted by the level they end at
local function choicesFor(level, wish)
    ---@type GFGuideChoice[]
    local choices = {}
    for _, group in ipairs(DungeonIndex.Groups(Sources.GetBases())) do
        if not Routes.Of(group.refs[1]) then
            for _, ref in ipairs(group.refs) do
                local low, high, isMeasured = Adapter.Levels(ref)
                if low and high and not isMeasured and high > level and low < wish.target and low < high and isFitting(ref, wish) then
                    choices[#choices + 1] = { ref = ref, low = low, high = high, hasDungeons = group.hasDungeons }
                end
            end
        end
    end
    table.sort(choices, function(a, b)
        if a.high ~= b.high then
            return a.high < b.high
        elseif a.low ~= b.low then
            return a.low < b.low
        end
        return a.ref.id < b.ref.id
    end)
    return choices
end

---@param choice GFGuideChoice
---@param wish GFIdealWish
---@return number
local function ownCost(choice, wish)
    local name = choice.ref.name .. " " .. choice.ref.group
    -- Area damage guides need a certain talent tree and a lot of practice.
    return (name:find("AoE") and SPECIAL or 0) + (next(wish.dungeons) and not choice.hasDungeons and WITHOUT_DUNGEONS or 0)
end

---@param from number
---@param to number
---@return number
local function levelCost(from, to)
    return to > from and (to - from) * GAP or (from - to) * OVERLAP
end

--- The best chain of guides from the character's level on.
---@param choices GFGuideChoice[]  sorted by the level they end at
---@param level number
---@param wish GFIdealWish
---@return GFGuideChoice[]
function Ideal.BestChain(choices, level, wish)
    ---@type table<GFGuideChoice, number>, table<GFGuideChoice, GFGuideChoice|nil>
    local costs, before = {}, {}
    ---@type table<GFGuideChoice, string|nil>
    local following = {}
    ---@type GFGuideChoice|nil
    local best
    local bestCost = math.max(0, wish.target - level) * GAP
    for i, choice in ipairs(choices) do
        local source = Sources.Get(choice.ref.sourceId)
        local nextRef = source and source.GetNext(choice.ref)
        following[choice] = nextRef and nextRef.id
        local own = ownCost(choice, wish)
        local cost = choice.cost and choice.cost + own + levelCost(level, choice.low) or math.huge
        for k = 1, i - 1 do
            local other = choices[k]
            if costs[other] < math.huge and other.high < choice.high and other.low <= choice.low and other.high > level then
                local change = following[other] == choice.ref.id and 0
                    or other.ref.group == choice.ref.group and SAME_SERIES or OTHER_SERIES
                local total = costs[other] + own + change + levelCost(other.high, choice.low)
                if total < cost then
                    cost, before[choice] = total, other
                end
            end
        end
        costs[choice] = cost
        local complete = cost + math.max(0, wish.target - choice.high) * GAP
        if complete < bestCost then
            best, bestCost = choice, complete
        end
    end
    ---@type GFGuideChoice[]
    local chain = {}
    while best do
        table.insert(chain, 1, best)
        best = before[best]
    end
    return chain
end

--- A chapter with the steps for the way the character plays.
---@param ref GFGuideRef
---@param wish GFIdealWish
---@return GFRouteChapter|nil
local function readChapter(ref, wish)
    local chapter = Adapter.ReadChapter(ref, 1, 1, true)
    if chapter then
        Lore.Keep(chapter, wish.groupQuests == true)
    end
    return chapter
end

---@param chapter GFRouteChapter
---@param facts GFFacts
---@return number  share of its quests that are done
---@return GFStep|nil first  first step with a place
local function lookInto(chapter, facts)
    local done, total = 0, 0
    ---@type GFStep|nil
    local first
    for _, step in ipairs(chapter.steps) do
        first = first or step.wx and step or nil
        for _, id in ipairs(step.turnins) do
            total, done = total + 1, done + (facts.IsDone(id) and 1 or 0)
        end
    end
    return total > 0 and done / total or 0, first
end

--- Builds the guide piece by piece. Runs in a coroutine.
---@param wish GFIdealWish
---@param route GFRoute
---@param pause fun(text: string, done: number, total: number)
local function build(wish, route, pause)
    local team = wish.team
    local facts, level = team and team.facts or Adapter.Facts(), team and team.level or UnitLevel("player")
    local player = ns.Trip.PlayerPoint()
    local active = Sources.GetActive()

    ---@type GFGuideChoice[]
    local chain = {}
    if wish.guides then
        local choices = choicesFor(level, wish)
        for i, choice in ipairs(choices) do
            pause(L.IDEAL_GUIDES, i, #choices)
            if choice.low <= level + 1 then
                local chapter = readChapter(choice.ref, wish)
                if chapter then
                    local done, first = lookInto(chapter, facts)
                    choice.cost = done * DONE + (active and active.id == choice.ref.id and RUNNING or 0)
                    if level <= HOME_LEVEL and player and first and (player.instance ~= first.instance
                        or math.sqrt((player.wx - first.wx) ^ 2 + (player.wy - first.wy) ^ 2) > HOME_YARDS) then
                        choice.cost = choice.cost + STRANGE_ZONE
                    end
                end
            else
                choice.cost = 0
            end
        end
        chain = Ideal.BestChain(choices, level, wish)
    end

    -- What the guides deal with is left to them.
    ---@type table<number, boolean>
    local reserved = {}
    ---@type { choice: GFGuideChoice, chapter: GFRouteChapter }[]
    local parts = {}
    for i, choice in ipairs(chain) do
        pause(L.IDEAL_GUIDES, i, #chain)
        local chapter = readChapter(choice.ref, wish)
        if chapter then
            parts[#parts + 1] = { choice = choice, chapter = chapter }
            for _, step in ipairs(chapter.steps) do
                if step.dungeon and wish.dungeons[step.dungeon] then
                    route.options.dungeons[step.dungeon] = true
                end
            end
        end
    end
    for _, part in ipairs(parts) do
        for _, step in ipairs(part.chapter.steps) do
            for _, id in ipairs(Recipe.IsActive(step, route.options) and step.accepts or {}) do
                reserved[id] = true
                if wish.skipCollect and not facts.IsOnQuest(id) and not facts.IsDone(id) and QuestPool.IsLongCollecting(id) then
                    route.options.drop[id] = true
                end
            end
        end
    end

    local builder = Recipe.Builder(route, facts)
    ---@type GFPoolQuest[]|nil
    local pool
    ---@type GFLore|nil
    local lore
    local scale = Composer.Scale()

    ---@type GFPathPoint|nil
    local point = player
    --- Fills the way between two levels with single quests.
    ---@param from number
    ---@param to number
    local function compose(from, to)
        if to <= from or not QuestData.IsAvailable() then
            return
        end
        lore = lore or Lore.Read(level, wish.target, wish.groupQuests == true, function(i, total)
            pause(L.IDEAL_GUIDES, i, total)
        end, team and team.Allows)
        pool = pool or QuestPool.Read(facts, {
            party = wish.isParty and Ideal.PartySize() or 1, lore = lore,
            groupQuests = wish.groupQuests == true, skipCollect = wish.skipCollect == true,
        }, function(i, total) pause(L.IDEAL_QUESTS, i, total) end)
        local composed, last = Composer.Compose(pool, {
            level = from, gate = level, point = point, done = builder.done, reserved = reserved,
        }, to, scale, function(reached) pause(L.IDEAL_WAY:format(reached), reached - level, wish.target - level) end)
        point = last or point
        for _, part in ipairs(composed) do
            ---@type GFOwnStep[], GFRecipeTask[]
            local own, tasks = {}, {}
            for i, task in ipairs(part.tasks) do
                ---@type GFRecipeTask
                local made = { kind = task.kind, level = task.level, quests = {} }
                ---@type GFOwnStep
                local step = { kind = task.kind, quests = {}, place = task.place, more = task.more, level = task.level }
                for k, quest in ipairs(task.quests) do
                    made.quests[k] = { id = quest.id, isGroup = quest.isGroup or nil }
                    step.quests[k] = {
                        id = quest.id, name = QuestData.Name(quest.id) or tostring(quest.id), objectives = #quest.objectives,
                        isGroup = quest.isGroup or nil,
                    }
                    if task.kind == "complete" then
                        step.creatures = quest.creatures
                        for n, place in ipairs(quest.objectives) do
                            made.first = made.first or place == task.place and n or nil
                        end
                    end
                end
                own[i], tasks[i] = step, made
            end
            builder:AddTasks(part.map, part.from, part.to, tasks, own, function(i)
                local steps, ref, lines = Lore.StepsFor(lore, part.tasks[i])
                if steps and ref then
                    tasks[i].guide, tasks[i].lines = Adapter.Print(ref), lines
                end
                return steps
            end)
            pause(L.IDEAL_WAY:format(part.to), part.to - level, wish.target - level)
        end
    end

    local reached = team and level or Composer.PlayerLevel()
    for i, part in ipairs(parts) do
        local choice, chapter = part.choice, part.chapter
        if choice.low - reached > SMALL_GAP then
            compose(reached, choice.low)
        end
        local start = 1
        if i == 1 then
            start = team and team.StartOf(choice.ref, chapter) or not team and Adapter.CurrentStep(choice.ref, chapter) or 1
        end
        point = builder:AddGuide(chapter, Adapter.Print(choice.ref), start) or point
        reached = math.max(reached, choice.high)
    end
    compose(reached, wish.target)
    route.reach = QuestData.IsAvailable() and wish.target or math.min(wish.target, math.floor(reached))

    ---@type table<string, boolean>  what the guides deal with, by short name or name
    local known = {}
    for _, tag in ipairs(Routes.GuideDungeons(route)) do
        known[tag] = true
    end
    for _, part in ipairs(parts) do
        local info = DungeonIndex.Get(part.choice.ref)
        for _, name in ipairs(info and info.visited or {}) do
            known[name] = true
        end
    end
    for _, dungeon in ipairs(QuestData.Dungeons()) do
        if wish.dungeons[dungeon.tag] and not known[dungeon.tag] and not known[Adapter.DungeonName(dungeon.tag)] then
            route.dungeons[#route.dungeons + 1] = dungeon.area
        end
    end
    pause(L.IDEAL_FINISH, 1, 1)
end

--- Players who do the quests together. Without a group yet: a common size.
---@return number
function Ideal.PartySize()
    local members = GetNumGroupMembers and GetNumGroupMembers() or 0
    return members > 1 and math.min(members, MAX_PARTY) or USUAL_PARTY
end

local token = 0

--- Makes the guide in small portions, so the game goes on meanwhile.
---@param wish GFIdealWish
---@param onProgress fun(text: string, done: number, total: number)
---@param onDone fun(route: GFRoute|nil, err: string|nil)
function Ideal.Create(wish, onProgress, onDone)
    token = token + 1
    local current, level = token, wish.team and wish.team.level or UnitLevel("player")
    local route = Routes.New((wish.team and L.IDEAL_GROUP_NAME or L.IDEAL_NAME):format(level, wish.target))
    if wish.team then
        route.share, route.shareLevel, route.shareTarget = Recipe.NewShare(), level, wish.target
        route.hasGroupQuests = wish.groupQuests == true
    end
    route.isComposed = true
    route.options.dungeons = {}
    local began = 0
    local thread = coroutine.create(function()
        build(wish, route, function(text, done, total)
            if debugprofilestop() - began > FRAME_MILLISECONDS then
                coroutine.yield(text, done, total)
            end
        end)
    end)
    local function go()
        if current ~= token then
            return
        end
        began = debugprofilestop()
        local ok, text, done, total = coroutine.resume(thread)
        if not ok then
            geterrorhandler()(text)
            onDone(nil, tostring(text))
        elseif coroutine.status(thread) ~= "dead" then
            onProgress(text, done, total)
            C_Timer.After(0, go)
        elseif #route.steps == 0 then
            onDone(nil, QuestData.IsAvailable() and L.IDEAL_NOTHING or L.IDEAL_NEEDS_DATA)
        else
            Routes.Replan(route)
            onDone(route, nil)
        end
    end
    C_Timer.After(0, go)
end

function Ideal.Cancel()
    token = token + 1
end
