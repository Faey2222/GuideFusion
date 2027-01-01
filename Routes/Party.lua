local _, ns = ...

local Wire, Adapter, Recipe, Routes = ns.Wire, ns.RouteAdapter, ns.Recipe, ns.Routes
local QuestData, Sources, Settings = ns.QuestData, ns.Sources, ns.Settings

-- What the players of a group who use GuideFusion tell each other: which guides they have,
-- what they have done, and which step they are at. Guides themselves are never sent, only
-- signs that show whether two players have the same one, and numbers of steps and quests.
---@class GFParty
---@field members GFPartyMember[]  the others, in the order of the group
---@field revision number          grows whenever something about them changes
---@field newcomers number         grows whenever somebody asks who is there
---@field offer GFOffer|nil        a guide somebody made for the group
local Party = { members = {}, revision = 0, newcomers = 0 }
ns.Party = Party

---@class GFPartyMember
---@field unit string
---@field name string        with surname
---@field shown string
---@field level number
---@field class string       "MAGE"
---@field classId number|nil
---@field raceId number|nil
---@field hasAddon boolean
---@field hasData boolean    has QuestieDB
---@field prints table<string, boolean>|nil
---@field done table<number, boolean>|nil
---@field log table<number, "log"|"ready">|nil
---@field place GFPlaceInGuide|nil
---@field outline { guide: string, steps: number, quests: table<number, boolean> }|nil  while a guide is synchronised
---@field tasksDone number
---@field tasks number
---@field have number|nil      of what the step wants collected or killed
---@field need number|nil
---@field counts GFMemberCount[]|nil  the same for each objective, not known from older versions
---@field experience GFExperience|nil  only from those who share it and can still rise
---@field figures GFFigures|nil  the exact numbers, not known from older versions
---@field goal GFMemberGoal|nil  where their guide leads
---@field company string|nil  whom they go along with
---@field tellsExperience boolean|nil  their GuideFusion tells it, or that there is nothing to tell
---@field problems string[]|nil  what they lack for the shared step
---@field answer { share: string, state: string }|nil

---@class GFMemberCount
---@field quest number
---@field objective number  its place in the quest
---@field have number
---@field need number

---@class GFExperience
---@field share number   0..1, how much of the level is done
---@field rested number  rested experience as a part of the level, can be more than 1
---@field worth number|nil  what finished quests give, as a part of the level, can be more than 1
---@field worthXP number|nil  the same as a number

--- The group as a guide for all of it sees it.
---@class GFTeam
---@field level number
---@field facts GFFacts
---@field Allows fun(ref: GFGuideRef): boolean  whether everybody has the guide
---@field StartOf fun(ref: GFGuideRef, chapter: GFRouteChapter): number|nil

---@class GFOffer
---@field from GFPartyMember
---@field recipe GFRecipe
---@field problem "guides"|"data"|nil
---@field isUpdate boolean

local PROTOCOL = 1
local PRINT_LENGTH = 10
local GREET_SECONDS, TICK_SECONDS, ASK_SECONDS, TELL_SECONDS = 1.5, 1, 30, 8
local MAX_UNITS = 4
-- Seconds until those who did not answer are asked again. A greeting can get lost, for example
-- in a long fight or while somebody is still loading.
local GREET_AGAIN = { 10, 30, 60, 120, 300 }
local BUILD_MILLISECONDS = 9
-- Experience changes with every kill, so it is only told now and then.
local EXPERIENCE_SECONDS = 5
-- More objectives than this in one step nobody could read in the group window.
local MAX_COUNTS = 6

---@type table<string, GFPartyMember>  also those who are offline for a moment
local known = {}
---@type (fun())[]
local listeners = {}

--- Calls back whenever something about the group changed.
---@param callback fun()
function Party.OnChange(callback)
    listeners[#listeners + 1] = callback
end

--- Tells everyone who listens.
function Party.Changed()
    Party.revision = Party.revision + 1
    for _, callback in ipairs(listeners) do
        callback()
    end
end

--- Characters of WoW Forever have a surname. The game gives it where other versions give the
--- realm, and names whoever sends a message "Name Surname", or "Name-Realm" elsewhere.
---@param unit string
---@return string|nil full
---@return string|nil short
local function nameOf(unit)
    local name, second = UnitName(unit)
    name, second = ns.Plain(name), ns.Plain(second)
    if type(name) ~= "string" or name == "" or name == UNKNOWNOBJECT then
        return nil, nil
    end
    -- The player's own name may come complete.
    local full = type(second) == "string" and second ~= "" and name .. " " .. second or name
    return full, name:match("^[^%s%-]+") or name
end

--- The player's name as the others know it.
---@return string|nil
function Party.OwnName()
    return (nameOf("player"))
end

--- Whoever is in the group and sent a message. Only the group can write there, so a first name
--- that nobody else has is enough if the game leaves out the rest.
---@param sender string
---@return GFPartyMember|nil
function Party.MemberOf(sender)
    local bare = sender:match("^[^%-]+") or sender
    ---@param full string|nil
    ---@return boolean
    local function isSender(full)
        return full ~= nil and (full == sender or full == bare or full == sender:gsub("%-", " "))
    end
    for _, member in ipairs(Party.members) do
        if isSender(member.name) then
            return member
        end
    end
    -- The game also returns what the player sent.
    local own, ownShort = nameOf("player")
    local first = bare:match("^%S+")
    if isSender(own) or first == ownShort then
        return nil
    end
    ---@type GFPartyMember|nil
    local found
    for _, member in ipairs(Party.members) do
        if member.shown == first then
            if found then
                return nil
            end
            found = member
        end
    end
    return found
end

--- Reads who is in the group.
---@return boolean hasNew
function Party.ReadRoster()
    ---@type GFPartyMember[]
    local members = {}
    local hasNew = false
    for i = 1, IsInGroup() and MAX_UNITS or 0 do
        local unit = "party" .. i
        local name, shown = nil, nil
        if UnitExists(unit) then
            name, shown = nameOf(unit)
        end
        if name and shown then
            local member = known[name]
            if not member then
                member, hasNew = { name = name, hasAddon = false, hasData = false, tasksDone = 0, tasks = 0, level = 0 }, true
                known[name] = member
            end
            local _, class, classId = UnitClass(unit)
            local _, _, raceId = UnitRace(unit)
            local level = ns.Plain(UnitLevel(unit))
            member.unit, member.shown = unit, shown
            member.class, member.classId, member.raceId = ns.Plain(class), ns.Plain(classId), ns.Plain(raceId)
            member.level = type(level) == "number" and level > 0 and level or member.level
            members[#members + 1] = member
        end
    end
    if #members == 0 then
        known, Party.offer = {}, nil
    end
    Party.members = members
    Party.Changed()
    return hasNew
end

--- Lowest level in the group, the player's own included.
---@return number|nil  nil without a group
function Party.LowestLevel()
    ---@type number|nil
    local lowest
    for _, member in ipairs(Party.members) do
        if member.level > 0 then
            lowest = math.min(lowest or UnitLevel("player"), member.level)
        end
    end
    return lowest
end
Routes.LowestLevel = Party.LowestLevel

---------------------------------------------------------------------------------------------
-- Greeting: who else has GuideFusion

---@param wantsAnswer boolean
local function greet(wantsAnswer)
    Wire.Send("H", ("%d;%d;%d;%d"):format(PROTOCOL, UnitLevel("player"), QuestData.IsAvailable() and 1 or 0, wantsAnswer and 1 or 0))
end

---@type string|nil, string|nil  progress as last sent
local told, toldCount, toldCounts
---@type string|nil, string|nil
local toldExperience, toldFigures, toldWorth
local experienceAt = 0
local tries, greetAt = 0, 0

--- Asks once more while somebody seems to be without GuideFusion.
function Party.GreetAgain()
    local wait = GREET_AGAIN[tries + 1]
    if not wait or GetTime() - greetAt < wait then
        return
    end
    for _, member in ipairs(Party.members) do
        if not member.hasAddon then
            tries, greetAt = tries + 1, GetTime()
            greet(true)
            return
        end
    end
end

Wire.On("H", function(sender, text)
    local member = Party.MemberOf(sender)
    local protocol, level, data, wants = text:match("^(%d+);(%d+);(%d);(%d)")
    if not member or tonumber(protocol) ~= PROTOCOL then
        return
    end
    member.hasAddon, member.hasData, member.level = true, data == "1", tonumber(level) or member.level
    if wants == "1" then
        told, toldCount, toldCounts, toldExperience, toldFigures, toldWorth = nil, nil, nil, nil, nil, nil -- a newcomer needs the place again as well
        Party.newcomers = Party.newcomers + 1
        C_Timer.After(GREET_SECONDS, function() greet(false) end)
    end
    Party.Changed()
end)

---------------------------------------------------------------------------------------------
-- State: guides and quests, only told when somebody plans a guide for the group

--- Rising numbers as their distances, which can be made very small.
---@param ids number[]  sorted
---@return string
local function writeIds(ids)
    local parts, last = {}, 0
    for i, id in ipairs(ids) do
        parts[i], last = id - last, id
    end
    return table.concat(parts, ",")
end

---@param text string
---@return table<number, boolean>
local function readIds(text)
    local ids, last = {}, 0
    for step in text:gmatch("%d+") do
        last = last + tonumber(step)
        ids[last] = true
    end
    return ids
end

Party.WriteIds, Party.ReadIds = writeIds, readIds

---@return string
local function writeState()
    local prints = {}
    for print in pairs(Adapter.Prints()) do
        prints[#prints + 1] = print
    end
    table.sort(prints)
    local facts = Adapter.Facts()
    ---@type number[], number[], number[]
    local done, log, ready = {}, {}, {}
    local ids = QuestData.IsAvailable() and QuestData.AllIds() or {}
    local sorted = {}
    for i, id in ipairs(ids) do
        sorted[i] = id
    end
    table.sort(sorted)
    for _, id in ipairs(sorted) do
        if facts.IsDone(id) then
            done[#done + 1] = id
        elseif facts.IsOnQuest(id) then
            table.insert(facts.IsReady(id) and ready or log, id)
        end
    end
    return table.concat({ table.concat(prints), writeIds(done), writeIds(log), writeIds(ready) }, ";")
end

local lastTold, lastAsked = -TELL_SECONDS, -ASK_SECONDS

Wire.On("Q", function(sender)
    if Party.MemberOf(sender) and Settings.Get("partyShare") and GetTime() - lastTold >= TELL_SECONDS then
        lastTold = GetTime()
        Wire.Send("S", Wire.Pack(writeState()))
    end
end)

Wire.On("S", function(sender, text)
    local member = Party.MemberOf(sender)
    local prints, done, log, ready = (member and Wire.Unpack(text) or ""):match("^(%x*);([%d,]*);([%d,]*);([%d,]*)$")
    if not (member and prints) then
        return
    end
    member.prints, member.done, member.log = {}, readIds(done), {}
    for print in prints:gmatch(("%x"):rep(PRINT_LENGTH)) do
        member.prints[print] = true
    end
    for id in pairs(readIds(log)) do
        member.log[id] = "log"
    end
    for id in pairs(readIds(ready)) do
        member.log[id] = "ready"
    end
    Party.Changed()
end)

--- Asks the others for their guides and quests, unless that was just done.
---@param isUrgent boolean|nil
function Party.Ask(isUrgent)
    local hasGap = false
    for _, member in ipairs(Party.members) do
        hasGap = hasGap or member.hasAddon and not member.prints
    end
    local wait = (isUrgent or hasGap) and TELL_SECONDS or ASK_SECONDS
    if #Party.members > 0 and GetTime() - lastAsked >= wait and Wire.Send("Q", "") then
        lastAsked = GetTime()
    end
end

--- How many guides the player and a member have in common.
---@param member GFPartyMember
---@return number|nil  nil while it is unknown
function Party.CommonWith(member)
    if not member.prints then
        return nil
    end
    local count = 0
    for print in pairs(Adapter.Prints()) do
        count = count + (member.prints[print] and 1 or 0)
    end
    return count
end

--- Members a guide can be made for.
---@return GFPartyMember[]
function Party.Partners()
    ---@type GFPartyMember[]
    local partners = {}
    for _, member in ipairs(Party.members) do
        if member.hasAddon and member.hasData then
            partners[#partners + 1] = member
        end
    end
    return partners
end

--- Everything a guide for the player and all partners has to know.
---@return GFTeam|nil
---@return "alone"|"waiting"|nil problem
function Party.Team()
    local partners = Party.Partners()
    if #partners == 0 then
        return nil, "alone"
    end
    local level = UnitLevel("player")
    for _, member in ipairs(partners) do
        if not (member.prints and member.done and member.log) then
            return nil, "waiting"
        end
        level = math.min(level, member.level)
    end
    local own = Adapter.Facts()
    ---@param id number
    ---@param test fun(member: GFPartyMember): boolean
    ---@return boolean
    local function all(id, test)
        for _, member in ipairs(partners) do
            if not test(member) then
                return false
            end
        end
        return true
    end
    ---@type GFFacts
    local facts = {
        level = level, greenRange = 5 + math.floor(level / 10),
        IsDone = function(id)
            return own.IsDone(id) and all(id, function(member) return member.done[id] == true end)
        end,
        IsOnQuest = function(id)
            return own.IsOnQuest(id) and all(id, function(member) return member.log[id] ~= nil end)
        end,
        IsReady = function(id)
            return own.IsReady(id) and all(id, function(member) return member.log[id] == "ready" end)
        end,
        IsPlanned = own.IsPlanned, QuestLevel = own.QuestLevel, Prerequisites = own.Prerequisites,
        Suits = function(id)
            return all(id, function(member) return QuestData.Suits(id, member.classId, member.raceId) end)
        end,
    }
    ---@type GFTeam
    return {
        level = level, facts = facts,
        Allows = function(ref)
            local print = Adapter.Print(ref)
            return print ~= nil and all(0, function(member) return member.prints[print] == true end)
        end,
        StartOf = function(ref, chapter)
            -- Where the last one of them is, if they all follow this guide already.
            local start = Adapter.CurrentStep(ref, chapter)
            local print = Adapter.Print(ref)
            for _, member in ipairs(partners) do
                local place = member.place
                if not (start and place and place.guide == print) then
                    return nil
                end
                for i = chapter.tips + 1, start - 1 do
                    if chapter.steps[i] and chapter.steps[i].line >= place.line then
                        start = i
                        break
                    end
                end
            end
            return start
        end,
    }, nil
end

---------------------------------------------------------------------------------------------
-- A guide for the group: only its recipe goes out, everyone makes it of their own guides

--- Offers a guide to everyone in the group who can use it.
---@param route GFRoute
---@param onProgress fun(sent: number, total: number)|nil
---@return boolean
function Party.Share(route, onProgress)
    local text = #Party.Partners() > 0 and Recipe.Write(route)
    if not text then
        return false
    end
    for _, member in ipairs(Party.members) do
        member.answer = member.hasAddon and { share = route.share, state = "asked" } or nil
    end
    Party.Changed()
    return Wire.Send("R", Wire.Pack(text), onProgress)
end

---@param share string
---@param state "yes"|"no"|"guides"|"data"|"failed"
local function answer(share, state)
    Wire.Send("A", share .. ";" .. state)
end

Wire.On("A", function(sender, text)
    local member = Party.MemberOf(sender)
    local share, state = text:match("^(%x+);(%l+)$")
    if member and share then
        member.answer = { share = share, state = state }
        Party.Changed()
    end
end)

Wire.On("R", function(sender, text)
    local member = Party.MemberOf(sender)
    local plain = member and Wire.Unpack(text)
    if not (member and plain) then
        return
    end
    local recipe, prints = Recipe.Read(plain)
    if not recipe then
        return
    end
    local needsData = false
    for _, chapter in ipairs(recipe.chapters) do
        needsData = needsData or chapter.tasks ~= nil
    end
    ---@type "guides"|"data"|nil
    local problem = needsData and not QuestData.IsAvailable() and "data" or Recipe.Missing(prints) > 0 and "guides" or nil
    Party.offer = { from = member, recipe = recipe, problem = problem, isUpdate = Routes.OfShare(recipe.share) ~= nil }
    if problem then
        answer(recipe.share, problem)
    end
    Party.Changed()
end)

function Party.Decline()
    local offer = Party.offer
    Party.offer = nil
    if offer and not offer.problem then
        answer(offer.recipe.share, "no")
    end
    Party.Changed()
end

--- Makes the offered guide in small portions and starts it.
---@param onProgress fun(done: number, total: number)
---@param onDone fun(route: GFRoute|nil, err: string|nil)
function Party.Accept(onProgress, onDone)
    local offer = Party.offer
    if not offer or offer.problem then
        return
    end
    Party.offer = nil
    local began = 0
    local thread = coroutine.create(function()
        return Recipe.Build(offer.recipe, function(done, total)
            if debugprofilestop() - began > BUILD_MILLISECONDS then
                coroutine.yield(done, total)
            end
        end)
    end)
    ---@param route GFRoute|nil
    ---@param err string|nil
    local function finish(route, err)
        answer(offer.recipe.share, route and "yes" or "failed")
        onDone(route, err)
        Party.Changed()
    end
    local function go()
        began = debugprofilestop()
        local ok, first, second = coroutine.resume(thread)
        if not ok then
            geterrorhandler()(first)
            finish(nil, tostring(first))
        elseif coroutine.status(thread) ~= "dead" then
            onProgress(first, second)
            C_Timer.After(0, go)
        elseif not first then
            finish(nil, ns.L.PARTY_NEEDS_GUIDES)
        else
            ---@type GFRoute
            local route = first
            local old = Routes.OfShare(route.share)
            if old then
                -- The same guide after a change: what lies behind the player stays as it was.
                route.id, route.name, route.version = old.id, old.name, old.version
                route.entries, route.omitted, route.ownSteps = old.entries, old.omitted, old.ownSteps
                route.nextUid = math.max(route.nextUid, old.nextUid)
                Routes.Replan(route)
            end
            local started, err = Routes.Start(route)
            finish(started and route or nil, err)
        end
    end
    C_Timer.After(0, go)
end

---------------------------------------------------------------------------------------------
-- Progress

--- Tasks of the current step.
---@return number done
---@return number total
---@return number have  of what is to be collected or killed
---@return number need
local function countTasks()
    local ref = Sources.GetActive()
    local source = ref and Sources.Get(ref.sourceId)
    local state = source and source.GetState(0)
    local done, total, have, need = 0, 0, 0, 0
    for _, step in ipairs(state and state.steps or {}) do
        for _, line in ipairs(step.isMain and step.lines or {}) do
            if line.Toggle then
                done, total = done + (line.isDone and 1 or 0), total + 1
                for a, b in line.text:gsub("|T.-|t", ""):gmatch("%f[%d](%d+)/(%d+)%f[%D]") do
                    have, need = have + math.min(tonumber(a) or 0, tonumber(b) or 0), need + tonumber(b)
                end
            end
        end
    end
    return done, total, have, need
end

--- What the current step wants collected or killed, each as "quest,objective,have,need". The others name it in their
--- own language.
---@return string  "-" if there is nothing, or something nobody could name
local function writeCounts()
    local ref = Sources.GetActive()
    local source = ref and Sources.Get(ref.sourceId)
    local state = source and source.GetState(0)
    ---@type string[]
    local parts = {}
    for _, step in ipairs(state and state.steps or {}) do
        for _, line in ipairs(step.isMain and step.lines or {}) do
            local have, need = line.text:gsub("|T.-|t", ""):match("%f[%d](%d+)/(%d+)%f[%D]")
            if line.Toggle and have then
                local index = line.questId and ns.QuestData.ObjectiveIn(line.questId, line.text)
                if not index or #parts == MAX_COUNTS then
                    return "-"
                end
                parts[#parts + 1] = ("%d,%d,%d,%d"):format(line.questId, index, math.min(tonumber(have) or 0, tonumber(need) or 0), tonumber(need) or 0)
            end
        end
    end
    return #parts > 0 and table.concat(parts, ";") or "-"
end

local NO_WORTH = "0;0"

--- The player's experience in thousandths of the level, "-" if there is nothing to tell.
---@return string
local function writeExperience()
    local xp, needed = ns.Plain(UnitXP("player")), ns.Plain(UnitXPMax("player"))
    if not Settings.Get("partyShare") or UnitLevel("player") >= ns.Composer.MAX_LEVEL
        or type(xp) ~= "number" or type(needed) ~= "number" or needed <= 0 then
        return "-"
    end
    local rested = ns.Plain(GetXPExhaustion()) or 0
    return ("%d;%d"):format(math.floor(math.min(1, xp / needed) * 1000), math.floor(math.min(9, rested / needed) * 1000))
end

--- The exact numbers, and the length of the session, which alone is no reason to tell them again.
---@return string text
---@return string length
local function writeFigures()
    local figures = ns.Session.Figures()
    if writeExperience() == "-" or not figures or not figures.seconds then
        return "-", ""
    end
    return ("%d;%d;%d;%d"):format(figures.xp, figures.needed, figures.rested, figures.gained), (";%d"):format(figures.seconds)
end

--- What the finished quests give: thousandths of the level and the number. A message of its own, as an older GuideFusion
--- would not understand a longer one about the experience.
---@return string
local function writeWorth()
    local needed = ns.Plain(UnitXPMax("player"))
    if writeExperience() == "-" then
        return NO_WORTH
    end
    local worth = ns.Session.Worth()
    return ("%d;%d"):format(math.floor(math.min(9, worth / needed) * 1000), math.min(worth, 999999999))
end

local function tellExperience()
    if toldExperience and GetTime() - experienceAt < EXPERIENCE_SECONDS then
        return
    end
    local text = writeExperience()
    if text ~= toldExperience and Wire.Send("X", text) then
        toldExperience, experienceAt = text, GetTime()
    end
    local worth = writeWorth()
    if worth ~= (toldWorth or NO_WORTH) and Wire.Send("W", worth) then
        toldWorth, experienceAt = worth, GetTime()
    end
    local figures, length = writeFigures()
    if figures ~= toldFigures and Wire.Send("E", figures .. length) then
        toldFigures, experienceAt = figures, GetTime()
    end
end

--- Tells the others where the player is, if that changed.
function Party.Tell()
    local hasListener = false
    for _, member in ipairs(Party.members) do
        hasListener = hasListener or member.hasAddon
    end
    if not hasListener then
        return
    end
    local text, count, counts = "-", "0;0", "-"
    local place = Settings.Get("partyShare") and Adapter.Place()
    if place then
        local done, total, have, need = countTasks()
        count, counts = ("%d;%d"):format(have, need), writeCounts()
        text = ("%s;%d;%d;%s;%d;%d;%d;%d"):format(place.guide, place.chapter, place.line, place.mark, place.step, place.total, done, total)
    end
    if text ~= told and Wire.Send("P", text) then
        told = text
    end
    if count ~= (toldCount or "0;0") and Wire.Send("O", count) then
        toldCount = count
    end
    if counts ~= (toldCounts or "-") and Wire.Send("C", counts) then
        toldCounts = counts
    end
    tellExperience()
end

Wire.On("X", function(sender, text)
    local member = Party.MemberOf(sender)
    if not member then
        return
    end
    local share, rested = text:match("^(%d%d?%d?%d?);(%d%d?%d?%d?)$")
    member.tellsExperience = true
    local before = member.experience
    member.experience = share and {
        share = math.min(1, tonumber(share) / 1000), rested = tonumber(rested) / 1000,
        worth = before and before.worth, worthXP = before and before.worthXP,
    } or nil
    Party.Changed()
end)

Wire.On("W", function(sender, text)
    local member = Party.MemberOf(sender)
    local experience = member and member.experience
    if not experience then
        return -- always told after the experience
    end
    local share, xp = text:match("^(%d%d?%d?%d?);(%d%d?%d?%d?%d?%d?%d?%d?%d?)$")
    local isWorth = share and tonumber(xp) > 0
    experience.worth, experience.worthXP = isWorth and tonumber(share) / 1000 or nil, isWorth and tonumber(xp) or nil
    Party.Changed()
end)

Wire.On("E", function(sender, text)
    local member = Party.MemberOf(sender)
    if not member then
        return
    end
    local numbers = {}
    for number in (text:match("^%d+;%d+;%d+;%d+;%d+$") or ""):gmatch("%d+") do
        numbers[#numbers + 1] = #number <= 9 and tonumber(number) or nil
    end
    local xp, needed, rested, gained, seconds = unpack(numbers)
    member.figures = seconds and needed > 0 and {
        xp = math.min(xp, needed), needed = needed, rested = rested, gained = gained, seconds = seconds, at = GetTime(),
    } or nil
    Party.Changed()
end)

Wire.On("O", function(sender, text)
    local member = Party.MemberOf(sender)
    local have, need = text:match("^(%d%d?%d?%d?%d?);(%d%d?%d?%d?%d?)$")
    if member and have then
        member.have, member.need = tonumber(have), tonumber(need)
        Party.Changed()
    end
end)

Wire.On("C", function(sender, text)
    local member = Party.MemberOf(sender)
    if not member then
        return
    end
    ---@type GFMemberCount[]
    local counts = {}
    for part in text:gmatch("[^;]+") do
        local quest, objective, have, need = part:match("^(%d%d?%d?%d?%d?%d?%d?),(%d%d?),(%d%d?%d?%d?%d?),(%d%d?%d?%d?%d?)$")
        if quest and #counts < MAX_COUNTS then
            counts[#counts + 1] = { quest = tonumber(quest), objective = tonumber(objective), have = tonumber(have), need = tonumber(need) }
        end
    end
    member.counts = #counts > 0 and counts or nil
    Party.Changed()
end)

Wire.On("P", function(sender, text)
    local member = Party.MemberOf(sender)
    if not member then
        return
    end
    local guide, chapter, line, mark, step, total, done, tasks =
        text:match("^(R?%x*);(%d+);(%-?%d+);([%w%+_]*);(%d+);(%d+);(%d+);(%d+)$")
    member.place = guide and {
        guide = guide, chapter = tonumber(chapter), line = tonumber(line), mark = mark, step = tonumber(step), total = tonumber(total),
    } or nil
    member.tasksDone, member.tasks = tonumber(done) or 0, tonumber(tasks) or 0
    Party.Changed()
end)

local clock, isGreetPending = 0, false
local events = CreateFrame("Frame")
events:SetScript("OnUpdate", function(_, elapsed)
    clock = clock + elapsed
    if clock >= TICK_SECONDS then
        clock = 0
        if #Party.members > 0 then
            Party.Tell()
            Party.GreetAgain()
        end
    end
end)

---@param event string
---@param unit string|nil
function Party.OnEvent(event, unit)
    if event == "UNIT_LEVEL" then
        if type(unit) ~= "string" or not unit:match("^party%d$") then
            return
        end
        local before = Party.LowestLevel()
        Party.ReadRoster()
        local id = Adapter.Progress()
        if Party.LowestLevel() ~= before and id and Routes.list[id] and Routes.list[id].share then
            Routes.AdaptSoon()
        end
        return
    end
    if event == "UNIT_NAME_UPDATE" and not (type(unit) == "string" and unit:match("^party%d$")) then
        return
    end
    local hasNew = Party.ReadRoster()
    if (hasNew or event == "PLAYER_ENTERING_WORLD") and #Party.members > 0 and not isGreetPending then
        isGreetPending = true
        C_Timer.After(GREET_SECONDS, function()
            isGreetPending, told, toldCount, toldCounts, toldExperience, toldFigures, toldWorth = false, nil, nil, nil, nil, nil, nil
            tries, greetAt = 0, GetTime()
            greet(true)
        end)
    end
end
for _, event in ipairs({ "GROUP_ROSTER_UPDATE", "PLAYER_ENTERING_WORLD", "UNIT_LEVEL", "UNIT_NAME_UPDATE" }) do
    events:RegisterEvent(event)
end
events:SetScript("OnEvent", function(_, event, unit) Party.OnEvent(event, unit) end)
