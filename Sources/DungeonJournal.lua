local _, ns = ...

local L, Adapter, Routes, QuestData = ns.L, ns.RouteAdapter, ns.Routes, ns.QuestData
local Tabs, Settings, Sources, Favorites = ns.Tabs, ns.Settings, ns.Sources, ns.Favorites

-- The addon DungeonJournal has a button that leads to all quests of a dungeon with an arrow
-- of its own. Its order of stops is taken over as a guide here, its windows stay closed.
-- All these guides also stand in the lists, without opening the journal.
---@class GFDungeonJournal
local Journal = {}
ns.DungeonJournal = Journal
Routes.origins.journal = "DungeonJournal"

---@class GFJournalStop
---@field id string             "take:12", "turn:12", "goto:12:34", "goto:12:o1", "goto:12:drop", "buy:12", "fp:..." or "entrance"
---@field title string|nil
---@field spot table            mapID, x and y from 0 to 1, label, detail, hint, noteKey, noteArg, useItem
---@field after table<string, boolean>  stops that come first

-- Some quests lead back into the dungeon after they were turned in outside. So the way goes
-- outside, first run, outside, second run and so on.
---@class GFJournalParts
---@field outside table<number, GFOwnStep[]>  number of runs before it -> steps
---@field runs table<number, GFOwnStep[]>
---@field last number                         number of runs

-- Where the game tells by its name that the player is inside. All others count as entered
-- at the door.
---@type table<string, number>
local AREAS = {
    ["Ragefire Chasm"] = 2437, ["The Deadmines"] = 1581, ["Wailing Caverns"] = 718, ["Shadowfang Keep"] = 209,
    ["Blackfathom Deeps"] = 719, ["The Stockade"] = 717, ["Gnomeregan"] = 721, ["Razorfen Kraul"] = 491,
    ["Razorfen Downs"] = 722, ["Uldaman"] = 1337, ["Zul'Farrak"] = 1176, ["Maraudon"] = 2100,
    ["Sunken Temple"] = 1477, ["Blackrock Depths"] = 1584, ["Lower Blackrock Spire"] = 1583,
    ["Upper Blackrock Spire"] = 1583, ["Scholomance"] = 2057, ["Stratholme: Living"] = 2017,
    ["Dire Maul: East"] = 2557, ["Dire Maul: West"] = 2557, ["Dire Maul: North"] = 2557,
}

-- Objectives this close to each other are one place to go to.
local SAME_AREA_YARDS = 400

---@return table|nil
local function getJournal()
    local journal = rawget(_G, "ForeverDungeonJournal_NS")
    return type(journal) == "table" and journal or nil
end

--- The journal only calls this to take a flight by itself. That is up to the switch in GuideFusion.
local function guardFlights()
    local journal = getJournal()
    if journal and type(journal.TakeRouteFlight) == "function" then
        journal.TakeRouteFlight = function() end
    end
end
guardFlights()

---@param text string
local function say(text)
    print("|cff18d2ffGuideFusion|r: " .. text)
end

--- Calls a function of the journal that may be missing in other versions.
---@param name string
---@return any  nil if it is missing or fails
local function ask(name, ...)
    local journal = getJournal()
    local call = journal and journal[name]
    if type(call) ~= "function" then
        return nil
    end
    local ok, result = pcall(call, ...)
    return ok and result or nil
end

---@param text any
---@return string|nil
local function plainText(text)
    if type(text) ~= "string" then
        return nil
    end
    text = strtrim((text:gsub("|T.-|t", ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("%s+", " ")))
    return text ~= "" and text or nil
end

---@param name string
---@return string
local function dungeonName(name)
    return plainText(ask("LocalizeDungeonName", name)) or name
end

--- What the journal remarks on a stop: a place to look at, a group to find.
---@param spot table
---@return string|nil
local function remarkOf(spot)
    local note = spot.noteKey and plainText(ask("L", spot.noteKey, spot.noteArg))
    if note and (note == spot.noteKey or note:find("%%[sd]")) then
        note = nil
    end
    return plainText(spot.hint) or note
end

---@param spot table
---@return table
local function localized(spot)
    local result = ask("LocalizeMapLocation", spot)
    return type(result) == "table" and result or spot
end

---@param spot table
---@param known GFPlace|nil  person or object from the quest data
---@param isTalk boolean     the label names somebody to talk to
---@return GFPlace
local function placeAt(spot, known, isTalk)
    local label = plainText(localized(spot).label) or ""
    local hasName = known ~= nil and known.name ~= "?"
    return {
        name = hasName and known.name or isTalk and (label:match("^(.-) — ") or label) or "",
        map = spot.mapID, x = spot.x * 100, y = spot.y * 100, isNpc = not hasName or known.isNpc,
    }
end

---@param id number
---@param only number|nil  a single objective
---@return { id: number, name: string, objectives: number, only: number|nil }
local function questInfo(id, title, only)
    local count = #QuestData.Objectives(id)
    if count == 0 and C_QuestLog and C_QuestLog.GetQuestObjectives then
        local ok, list = pcall(C_QuestLog.GetQuestObjectives, id)
        count = ok and type(list) == "table" and #list or 0
    end
    return { id = id, name = QuestData.Name(id) or plainText(title) or tostring(id), objectives = count, only = only }
end

--- What the game says about the objectives of a quest, nothing if it does not know them yet.
---@param id number
---@return table[]
local function progressOf(id)
    local ask = C_QuestLog and C_QuestLog.GetQuestObjectives
    local ok, list = pcall(ask or tostring, id)
    return ok and type(list) == "table" and list or {}
end

--- Whether the objectives have the same numbers in the quest data and in the game. The game lists creatures and
--- objects as they come and the items behind them, the quest data sorts them by kind.
---@param id number
---@param objectives GFObjectiveInfo[]
---@return boolean
local function hasSameOrder(id, objectives)
    local known = #progressOf(id)
    if known > 0 and known ~= #objectives then
        return false
    end
    ---@type table<string, boolean>
    local seen = {}
    for _, objective in ipairs(objectives) do
        if objective.kind == "event" or objective.kind == "kill" and (seen.object or seen.item) or objective.kind == "object" and seen.kill then
            return #objectives == 1
        end
        seen[objective.kind] = true
    end
    return true
end

---@param place GFPlace|nil
---@return GFPathPoint|nil
local function pointOf(place)
    if not (place and place.map and place.x and place.y) then
        return nil
    end
    local wx, wy, instance = ns.Geo.ToWorld(place.map, place.x / 100, place.y / 100)
    return wx and wy and { wx = wx, wy = wy, instance = instance } or nil
end

---@param a GFPlace|nil
---@param b GFPlace|nil
---@return number  very far if there is no direct way
local function yardsBetween(a, b)
    local first, second = pointOf(a), pointOf(b)
    return first and second and ns.Journey.Distance(first, second) or math.huge
end

--- Items a stop asks for, as { number, count }.
---@param sources (table|nil)[]  entries of the journal about the quest
---@param item number|nil         only this one
---@return { id: number, count: number }[]
local function itemsOf(sources, item)
    ---@type { id: number, count: number }[]
    local found = {}
    local fields = item and { "routePickups", "routeGoals", "requiredItems" } or { "routeBuy", "routeRunBuy" }
    for _, source in ipairs(sources) do
        for _, field in ipairs(fields) do
            for _, entry in ipairs(type(source[field]) == "table" and source[field] or {}) do
                local id = type(entry) == "table" and tonumber(entry[1])
                if id and (not item or id == item) then
                    found[#found + 1] = { id = id, count = tonumber(entry.count) or tonumber(entry[3]) or tonumber(entry[2]) or 1 }
                    if item then
                        return found
                    end
                end
            end
        end
    end
    return item and { { id = item, count = 1 } } or found
end

--- Whether two steps in a row happen in one conversation.
---@param a GFOwnStep|nil
---@param b GFOwnStep
---@return boolean
local function belongTogether(a, b)
    return a ~= nil and a.kind == b.kind and (a.kind == "accept" or a.kind == "turnin") and a.place ~= nil and b.place ~= nil
        and a.place.name == b.place.name and a.place.name ~= "" and a.place.map == b.place.map and a.note == b.note
        and math.abs(a.place.x - b.place.x) + math.abs(a.place.y - b.place.y) < 1
end

--- Turns the journal's stops for one dungeon into steps.
---@param name string           as the journal calls the dungeon
---@param plan GFJournalStop[]
---@param facts GFFacts
---@param seen table<string, boolean>  stops of other wings
---@param parts GFJournalParts
local function translate(name, plan, facts, seen, parts)
    local journal = getJournal()
    local dungeon = journal and journal.DB and journal.DB[name] or {}
    local details = journal and journal.QUEST_PREREQ_DETAILS or {}
    ---@type table<string, GFJournalStop>
    local byId = {}
    for _, stop in ipairs(plan) do
        byId[stop.id] = stop
    end
    ---@type table<number, table>
    local quests = {}
    for _, quest in ipairs(dungeon.quests or {}) do
        if type(quest) == "table" and quest.id then
            quests[quest.id] = quest
        end
    end

    ---@type table<string, number>
    local runsBefore = {}
    --- How often the player has to be in the dungeon before a stop.
    ---@param id string
    ---@return number
    local function runsOf(id)
        if not runsBefore[id] then
            runsBefore[id] = 0
            local after = byId[id] and byId[id].after or {}
            local runs = 0
            for needed in pairs(after) do
                if needed ~= "entrance" then
                    runs = math.max(runs, runsOf(needed))
                end
            end
            if after.entrance then
                -- What was accepted after a run needs the next one, if there is anything to do.
                local quest = tonumber(id:match("^turn:(%d+)$"))
                local taken = quest and byId["take:" .. quest]
                local isErrand = quest and QuestData.Exists(quest) and #QuestData.Objectives(quest) == 0
                runs = math.max(runs, 1, taken and runsOf(taken.id) + (isErrand and 0 or 1) or 1)
            end
            runsBefore[id] = runs
        end
        return runsBefore[id]
    end

    ---@type GFOwnStep[]
    local list = {}
    ---@param target GFOwnStep[]
    ---@param step GFOwnStep
    local function add(target, step)
        local last = target[#target]
        if last and belongTogether(last, step) then
            for _, quest in ipairs(step.quests) do
                last.quests[#last.quests + 1] = quest
            end
        else
            target[#target + 1] = step
        end
    end

    ---@type table<number, boolean>, table<number, boolean>
    local accepted, worked = {}, {}
    ---@type table<number, table<number, boolean>>  quest -> objectives with a step of their own
    local covered = {}
    ---@type table<number, { first: GFOwnStep[], work: GFOwnStep, last: GFOwnStep[] }>
    local runs = {}
    ---@param number number
    ---@return { first: GFOwnStep[], work: GFOwnStep, last: GFOwnStep[] }
    local function runAt(number)
        runs[number] = runs[number] or { first = {}, work = { kind = "complete", quests = {} }, last = {} }
        return runs[number]
    end

    ---@param number number  of the run
    ---@param id number
    ---@param title string|nil
    local function workInside(number, id, title)
        local info, inside = questInfo(id, title), runAt(number).work
        if info.objectives > 0 and not facts.IsReady(id) then
            inside.quests[#inside.quests + 1] = info
        end
    end

    ---@param stop GFJournalStop
    ---@param id number
    local function take(stop, id)
        accepted[id] = true
        local start = QuestData.Start(id)
        -- Without anybody who gives it, the quest comes from an item to be found there.
        local isFound = start == nil and QuestData.Exists(id)
        local spot = localized(stop.spot)
        add(list, {
            kind = "accept", quests = { questInfo(id, stop.title) }, place = placeAt(stop.spot, start, not isFound),
            note = isFound and plainText(spot.detail or spot.label) or remarkOf(stop.spot),
        })
    end

    --- Objectives far from each other get steps of their own, or the way would only lead to the first.
    ---@param id number
    ---@param title string|nil
    ---@param objectives GFObjectiveInfo[]
    local function workByArea(id, title, objectives)
        ---@type { place: GFPlace|nil, step: GFOwnStep }[]
        local areas = {}
        local progress = facts.IsOnQuest(id) and progressOf(id) or {}
        for i, objective in ipairs(objectives) do
            if not (covered[id] and covered[id][i]) and not (progress[i] and progress[i].finished) then
                local place = objective.place and objective.place.map and objective.place or nil
                ---@type { place: GFPlace|nil, step: GFOwnStep }|nil
                local area
                for _, each in ipairs(areas) do
                    if not area and (not place and not each.place or yardsBetween(place, each.place) <= SAME_AREA_YARDS) then
                        area = each
                    end
                end
                if not area then
                    area = { place = place, step = { kind = "complete", quests = {}, place = place, more = {}, creatures = {} } }
                    areas[#areas + 1] = area
                elseif place then
                    table.insert(area.step.more, place)
                end
                table.insert(area.step.quests, questInfo(id, title, i))
                if place and place.isNpc then
                    table.insert(area.step.creatures, place.name)
                end
            end
        end
        -- From one to the nearest next.
        local from = list[#list] and list[#list].place
        while #areas > 0 do
            local best, distance = 1, math.huge
            for i, area in ipairs(areas) do
                local yards = yardsBetween(from, area.place)
                if yards < distance then
                    best, distance = i, yards
                end
            end
            local area = table.remove(areas, best)
            add(list, area.step)
            from = area.place or from
        end
    end

    ---@param id number
    ---@param title string|nil
    local function workOutside(id, title)
        local info = questInfo(id, title)
        if worked[id] or info.objectives == 0 or facts.IsReady(id) then
            return
        end
        worked[id] = true
        local objectives = QuestData.Objectives(id)
        if #objectives > 1 and hasSameOrder(id, objectives) then
            workByArea(id, title, objectives)
            return
        end
        local step = { kind = "complete", quests = { info }, more = {}, creatures = {} }
        for _, objective in ipairs(objectives) do
            local place = objective.place
            if place and place.map then
                if step.place then
                    step.more[#step.more + 1] = place
                else
                    step.place = place
                end
            end
            if place and place.isNpc then
                step.creatures[#step.creatures + 1] = place.name
            end
        end
        local target = (details[id] or quests[id] or {}).objectiveMap
        if not step.place and type(target) == "table" and target.mapID and target.x and target.y then
            step.place = placeAt(target, nil, false)
        end
        add(list, step)
    end

    ---@param stop GFJournalStop
    ---@param id number
    local function turnIn(stop, id)
        local isTaken = accepted[id] or facts.IsOnQuest(id)
        if stop.after.entrance then
            local run = runsOf(stop.id)
            if not isTaken then
                local start = QuestData.Start(id)
                local first = runAt(run).first
                first[#first + 1] = { kind = "accept", quests = { questInfo(id, stop.title) },
                    place = start and { name = start.name, isNpc = start.isNpc } }
            end
            workInside(run, id, stop.title)
        else
            if not isTaken then
                local item = stop.spot.useItem
                add(list, { kind = "accept", quests = { questInfo(id, stop.title) },
                    note = item and L.OWN_USE:format(tostring(item[2])) or nil })
            end
            workOutside(id, stop.title)
        end
        accepted[id] = true
        add(list, { kind = "turnin", quests = { questInfo(id, stop.title) },
            place = placeAt(stop.spot, QuestData.Finish(id), true), note = remarkOf(stop.spot) })
    end

    ---@param stop GFJournalStop
    ---@param id number
    ---@param what string|nil
    local function work(stop, id, what)
        local about = { quests[id] or {}, details[id] or {} }
        local place = placeAt(stop.spot, nil, false)
        local spot = localized(stop.spot)
        local note = plainText(spot.detail) or remarkOf(stop.spot) or plainText(spot.label)
        if what == "drop" or what == "accept" then
            local item = about[1].startItem or about[2].startItem
            if what == "drop" and type(item) == "table" and tonumber(item[1]) then
                add(list, { kind = "collect", quests = {}, items = { { id = item[1], count = 1 } }, place = place, note = note })
            end
            accepted[id] = true
            add(list, { kind = "accept", quests = { questInfo(id, stop.title) }, place = place,
                note = item and L.OWN_USE:format(tostring(item[2])) or note })
        elseif tonumber(what) then
            local objectives = QuestData.Objectives(id)
            for i, objective in ipairs(hasSameOrder(id, objectives) and objectives or {}) do
                if objective.item == tonumber(what) then
                    covered[id] = covered[id] or {}
                    covered[id][i] = true
                    add(list, { kind = "complete", quests = { questInfo(id, stop.title, i) }, place = place, note = note,
                        creatures = { objective.place and objective.place.isNpc and objective.place.name or nil } })
                    return
                end
            end
            add(list, { kind = "collect", quests = {}, items = itemsOf(about, tonumber(what)), place = place, note = note })
        else
            worked[id] = true
            local info = questInfo(id, stop.title, tonumber(what and what:match("^o(%d+)$")))
            add(list, { kind = info.objectives > 0 and "complete" or "visit", quests = { info }, place = place, note = note })
        end
    end

    local entrance = byId.entrance
    local position = {}
    for i, stop in ipairs(plan) do
        position[stop] = i
    end
    ---@type GFJournalStop[]
    local ordered = {}
    for i, stop in ipairs(plan) do
        ordered[i] = stop
    end
    table.sort(ordered, function(a, b)
        local first, second = runsOf(a.id), runsOf(b.id)
        if first ~= second then
            return first < second
        end
        return position[a] < position[b]
    end)
    for _, stop in ipairs(ordered) do
        local kind, id, what = stop.id:match("^(%a+):(%d+):?(.*)$")
        local quest = tonumber(id)
        local number = runsOf(stop.id)
        parts.outside[number] = parts.outside[number] or {}
        parts.last = math.max(parts.last, number)
        list = parts.outside[number]
        if stop.id ~= "entrance" and quest and not seen[stop.id] and type(stop.spot) == "table" and stop.spot.x and stop.spot.y then
            seen[stop.id] = true
            if kind == "take" then
                take(stop, quest)
            elseif kind == "turn" then
                turnIn(stop, quest)
            elseif kind == "goto" then
                work(stop, quest, what ~= "" and what or nil)
            elseif kind == "buy" then
                add(list, { kind = "collect", quests = {}, items = itemsOf({ quests[quest] or {}, details[quest] or {} }),
                    place = placeAt(stop.spot, nil, false), note = plainText(stop.title) })
            end
        end
    end
    if not entrance then
        return
    end

    -- Nobody outside waits for these: they are turned in where they are done.
    for _, quest in ipairs(dungeon.quests or {}) do
        local id = type(quest) == "table" and quest.id
        if id and not byId["turn:" .. id] and not seen["inside:" .. id] and not facts.IsDone(id)
            and (accepted[id] or facts.IsOnQuest(id)) then
            seen["inside:" .. id] = true
            local number = byId["take:" .. id] and runsOf("take:" .. id) + 1 or 1
            workInside(number, id, quest.name)
            local finish, last = QuestData.Finish(id), runAt(number).last
            last[#last + 1] = { kind = "turnin", quests = { questInfo(id, quest.name) },
                place = finish and { name = finish.name, isNpc = finish.isNpc } }
        end
    end
    local door = placeAt(entrance.spot, nil, false)
    door.name = dungeonName(name)
    local note = remarkOf(entrance.spot) or plainText(localized(entrance.spot).detail)
    runAt(1)
    for number, run in pairs(runs) do
        parts.last = math.max(parts.last, number)
        local steps = parts.runs[number] or {}
        parts.runs[number] = steps
        steps[#steps + 1] = { kind = "enter", quests = {}, place = door, dungeon = { area = AREAS[name], name = door.name }, note = note }
        for _, step in ipairs(run.first) do
            steps[#steps + 1] = step
        end
        if #run.work.quests > 0 then
            steps[#steps + 1] = run.work
        end
        for _, step in ipairs(run.last) do
            steps[#steps + 1] = step
        end
    end
end

--- Levels the journal gives for the dungeons, as in "17-24".
---@param names string[]
---@return string|nil
local function levelsOf(names)
    local journal = getJournal()
    ---@type number|nil, number|nil
    local low, high
    for _, name in ipairs(names) do
        local first, last = tostring(journal and journal.DB and journal.DB[name] and journal.DB[name].level):match("(%d+)%s*%-%s*(%d+)")
        if first then
            low, high = math.min(low or 60, tonumber(first)), math.max(high or 1, tonumber(last))
        end
    end
    return low and ("%d-%d"):format(low, high) or nil
end

---@param names string[]  one dungeon or all wings of it
---@return string title
---@return string withLevels
local function titleOf(names)
    local title = dungeonName(names[1])
    if #names > 1 then
        title = title:match("^(.-):") or title
    end
    local levels = levelsOf(names)
    return title, (levels and levels .. " " or "") .. title
end

---@param names string[]
---@return string
local function originOf(names)
    return "journal:" .. (names[1]:match("^Dire Maul") or names[1])
end

--- Makes a guide out of the journal's stops, or renews the one made earlier.
---@param names string[]  one dungeon or all wings of it
---@return GFRoute|nil    nil if there is nothing to do
function Journal.Build(names)
    local journal = getJournal()
    local facts = Adapter.Facts()
    ---@type GFJournalParts
    local parts = { outside = {}, runs = {}, last = 0 }
    local seen = {}
    local commit = journal.RouteCommit and journal.RouteCommit.Store
    for _, name in ipairs(names) do
        -- Planning leaves a mark that only its own arrow needs, and that one keeps its own.
        local mark = commit and commit()[name]
        local plan = journal.RoutePlan(name)
        if commit then
            commit()[name] = mark
        end
        translate(name, plan, facts, seen, parts)
    end
    ---@type GFOwnStep[]
    local own = {}
    for number = 0, parts.last do
        for _, list in ipairs({ parts.runs[number] or {}, parts.outside[number] or {} }) do
            for _, step in ipairs(list) do
                own[#own + 1] = step
            end
        end
    end
    if #own == 0 then
        return nil
    end
    local title, withLevels = titleOf(names)
    return Routes.FromSteps(originOf(names), title, withLevels, own)
end

--- Opens the guide beside the others and starts it at its first step.
---@param names string[]
---@return boolean isHandled  false if the journal shall lead by itself
local function open(names)
    if InCombatLockdown() then
        ns.Notice.Fail(L.IN_COMBAT)
        return true
    end
    local ok, route = pcall(Journal.Build, names)
    if not ok then
        geterrorhandler()(route)
        return false
    elseif not route then
        ns.Notice.Fail(L.JOURNAL_NOTHING:format(dungeonName(names[1])))
        return true
    end
    local isSaved, problem = Routes.Save(route)
    if not isSaved then
        ns.Notice.Fail(tostring(problem))
        return false
    end
    local isOpen, err = Tabs.Open(Adapter.RefOf(route, 1))
    if isOpen then
        isOpen, err = Adapter.Activate(route)
    end
    Tabs.Report(isOpen, err)
    if isOpen then
        ns.Trip.Refresh()
        say(L.JOURNAL_OPENED:format(route.name))
    end
    return true
end

--- Takes the place of the journal's own way of leading. Its questions beforehand stay.
function Journal.Install()
    local journal = getJournal()
    if not journal or Journal.isInstalled or type(journal.StartRoute) ~= "function"
        or type(journal.ToggleRoute) ~= "function" or type(journal.RoutePlan) ~= "function" then
        return
    end
    Journal.isInstalled = true
    local start, toggle = journal.StartRoute, journal.ToggleRoute
    ---@type string[]
    local names = {}
    local isPending = false
    journal.ToggleRoute = function(...)
        names = {}
        return toggle(...)
    end
    journal.StartRoute = function(name)
        if not Settings.Get("journalRoute") or #Sources.Available() == 0 then
            return start(name)
        elseif not name then
            return
        end
        if not tContains(names, name) then
            names[#names + 1] = name
        end
        -- All wings of a dungeon are started at once and become one guide.
        if isPending then
            return
        end
        isPending = true
        C_Timer.After(0, function()
            isPending = false
            local wanted = names
            -- An arrow from before would go on beside the guide.
            for other in pairs(journal.ROUTE_DUNGEONS or {}) do
                if ask("IsRouteOn", other) then
                    ask("StopRoute", other)
                end
            end
            if not open(wanted) then
                for _, wing in ipairs(wanted) do
                    start(wing)
                end
            end
        end)
    end
end

-- The journal's routes in the lists of guides ------------------------------------------------

-- Only offers them: looking at one just plans it, starting it makes a route of the player.
---@type GFSource|table
local Catalog = { id = "journal", title = "DungeonJournal", isForeign = true, isFixed = true, isCatalog = true, group = L.JOURNAL_GROUP }

---@return boolean
function Catalog.IsAvailable()
    local journal = getJournal()
    return journal ~= nil and type(journal.RoutePlan) == "function" and type(journal.ROUTE_DUNGEONS) == "table"
        and ns.RestedXP.source.IsAvailable()
end

---@type GFGuideRef[], string|nil
local offered, offeredFor = {}, nil

--- One guide for each dungeon the character's faction has quests for, wings together.
---@return GFGuideRef[]
local function offers()
    local journal, faction = getJournal(), UnitFactionGroup("player")
    local revision = tostring(faction) .. UnitLevel("player")
    if not journal or offeredFor == revision then
        return offered
    end
    offered, offeredFor = {}, revision
    ---@param name string
    ---@return boolean
    local function isOpen(name)
        local sides = journal.ROUTE_DUNGEONS[name]
        return type(sides) == "table" and sides[faction] == true
    end
    ---@type table<string, boolean>
    local seen = {}
    for name in pairs(journal.ROUTE_DUNGEONS) do
        if isOpen(name) and not seen[name] then
            ---@type string[]
            local names = {}
            for _, wing in ipairs(journal.ROUTE_WINGS and journal.ROUTE_WINGS[name] or { name }) do
                if isOpen(wing) then
                    names[#names + 1], seen[wing] = wing, true
                end
            end
            local _, title = titleOf(names)
            offered[#offered + 1] = {
                id = originOf(names), sourceId = Catalog.id, name = title, group = Catalog.group, revision = revision,
                handle = { name = title, names = names },
            }
        end
    end
    ---@param ref GFGuideRef
    ---@return number
    local function lowOf(ref)
        return tonumber(ref.name:match("^(%d+)%-")) or math.huge
    end
    table.sort(offered, function(a, b)
        if lowOf(a) ~= lowOf(b) then
            return lowOf(a) < lowOf(b)
        end
        return a.name < b.name
    end)
    return offered
end

--- Those that were started stand in the lists as routes already.
---@return GFGuideRef[]
function Catalog.GetGuides()
    ---@type table<string, boolean>
    local isMade = {}
    for _, route in pairs(Routes.list) do
        isMade[route.origin or ""] = true
    end
    ---@type GFGuideRef[]
    local refs = {}
    for _, ref in ipairs(offers()) do
        if not isMade[ref.id] then
            refs[#refs + 1] = ref
        end
    end
    return refs
end

---@return GFGuideRef[]
function Catalog.GetOffers()
    ---@type table<string, GFRoute>
    local made = {}
    for _, route in pairs(Routes.list) do
        if route.origin then
            made[route.origin] = route
        end
    end
    ---@type GFGuideRef[]
    local refs = {}
    for i, ref in ipairs(offers()) do
        refs[i] = made[ref.id] and Adapter.RefOf(made[ref.id], 1) or ref
    end
    return refs
end

---@param ref GFGuideRef
---@return GFChapter|nil
---@return string|nil err
function Catalog.ReadChapter(ref)
    local ok, route = pcall(Journal.Build, ref.handle.names)
    if not ok then
        geterrorhandler()(route)
        return nil, ref.name
    end
    local chapter = route and Adapter.Preview(route)[1]
    if not chapter then
        return { ref = ref, name = ref.name, nodes = {}, dungeons = { (titleOf(ref.handle.names)) }, skippedDungeons = {},
            steps = 0, quests = 0, questIds = {}, goals = {} }, nil
    end
    chapter.ref, chapter.name = ref, ref.name
    if #chapter.dungeons == 0 then
        chapter.dungeons[1] = titleOf(ref.handle.names) -- all that is left to do lies outside
    end
    return chapter, nil
end

--- Counts all quests the journal has for the character, also those no route leads to yet.
---@param ref GFGuideRef
---@return number done
---@return number total
function Catalog.CountDone(ref)
    local journal, faction = getJournal(), UnitFactionGroup("player")
    ---@type table<number, boolean>
    local seen = {}
    local done, total = 0, 0
    for _, name in ipairs(ref.handle.names) do
        local dungeon = journal and journal.DB and journal.DB[name]
        for _, quest in ipairs(type(dungeon) == "table" and dungeon.quests or {}) do
            local id = type(quest) == "table" and quest.id
            if id and not seen[id] and not quest.repeatable and not quest.hideFromMainList
                and (quest.faction == faction or quest.faction == "Both" or quest.faction == "Neutral")
                and (type(journal.QuestCountsForCharacter) ~= "function" or ask("QuestCountsForCharacter", quest))
                and not ask("IsQuestLost", quest) then
                seen[id] = true
                done, total = done + (ask("QuestTurnedIn", id) and 1 or 0), total + 1
            end
        end
    end
    return done, total
end

---@param ref GFGuideRef
---@return GFGuideRef|nil
---@return string|nil err
function Catalog.Adopt(ref)
    if InCombatLockdown() then
        return nil, L.IN_COMBAT
    end
    local ok, route = pcall(Journal.Build, ref.handle.names)
    if not ok then
        geterrorhandler()(route)
        return nil, L.READ_FAILED:format(ref.name)
    elseif not route then
        return nil, L.JOURNAL_NOTHING:format((titleOf(ref.handle.names)))
    end
    local isSaved, problem = Routes.Save(route)
    if not isSaved then
        return nil, problem
    end
    Adapter.Rewind(route)
    local made = Adapter.RefOf(route, 1)
    if Favorites.Has(ref) then
        Favorites.Toggle(ref)
        Favorites.Toggle(made)
    end
    return made, nil
end

-- It never leads by itself, so there is nothing to follow.
local function nothing() end
---@return table
local function none()
    return {}
end
Catalog.GetActive, Catalog.GetNext, Catalog.GetState = nothing, nothing, nothing
Catalog.OnGuideChanged, Catalog.OnStepChanged, Catalog.GoToStep, Catalog.SetStep = nothing, nothing, nothing, nothing
Catalog.SetVisible, Catalog.FlightSeconds, Catalog.GetStepLines = nothing, nothing, none
Catalog.GetStepList, Catalog.GetFlights, Catalog.GetTimers, Catalog.GetButtons = none, none, none, none
Catalog.GetStepText = function() return "", false end
Catalog.Activate = function() return false, L.GUIDE_GONE end
Sources.Register(Catalog)

--- The route has done its duty and goes. The journal offers it again, with the quests that are open by then.
---@param route GFRoute
function Journal.Renew(route)
    local ref = Adapter.RefOf(route, 1)
    local isFavorite = Favorites.Has(ref)
    if isFavorite then
        Favorites.Toggle(ref)
    end
    Routes.Delete(route)
    for _, offer in ipairs(isFavorite and offers() or {}) do
        if offer.id == route.origin and not Favorites.Has(offer) then
            Favorites.Toggle(offer)
        end
    end
end

local events = CreateFrame("Frame")
events:RegisterEvent("PLAYER_LOGIN")
events:SetScript("OnEvent", Journal.Install)
