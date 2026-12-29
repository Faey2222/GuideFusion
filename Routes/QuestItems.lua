local _, ns = ...

local QuestData = ns.QuestData

-- Looks at the quest items in the bags: which are still needed, and which are left over from
-- quests that are finished. Whatever is not certain counts as unclear, never as left over.
---@class GFQuestItems
local QuestItems = {}
ns.QuestItems = QuestItems

---@alias GFItemVerdict "needed"|"unclear"|"useless"

---@class GFBagItem
---@field id number
---@field name string
---@field icon number|string|nil
---@field count number
---@field places { bag: number, slot: number, count: number }[]
---@field startsQuest number|nil
---@field isEquipment boolean
---@field isUsable boolean

---@class GFItemReport
---@field item GFBagItem
---@field verdict GFItemVerdict
---@field reason string            key of the text that explains it
---@field quests number[]          the quests it is about

---@class GFQuestState
---@field IsDone fun(id: number): boolean
---@field IsOnQuest fun(id: number): boolean

local QUEST_CLASS, KEY_CLASS = 12, 13
local QUEST_BIND = 4
local LAST_BAG = 5 -- with the bag for reagents, if there is one
local FRAME_MILLISECONDS = 8

-- item -> quests that ask for it or hand it out; quest -> quests that come after it
---@type table<number, number[]>|nil, table<number, number[]>
local questsOf, following = nil, {}
-- Items that are handed out or needed on the way. Later quests may use them without
-- saying so. What is only collected goes to the person who asked for it.
---@type table<number, boolean>
local tools = {}
---@type (fun())[]|nil  who waits for the index while it is being made
local waiting

---@return boolean
function QuestItems.IsReady()
    return questsOf ~= nil
end

---@param map table<number, number[]>
---@param key number|nil
---@param id number
local function put(map, key, id)
    if not key or key == 0 then
        return
    end
    local list = map[key]
    if not list then
        list = {}
        map[key] = list
    end
    if list[#list] ~= id then
        list[#list + 1] = id
    end
end

--- Reads once which quest deals with which item, in small portions.
---@param onDone fun()
function QuestItems.Prepare(onDone)
    if waiting then
        waiting[#waiting + 1] = onDone
        return
    elseif questsOf or not QuestData.IsAvailable() then
        onDone()
        return
    end
    waiting = { onDone }
    ---@type table<number, number[]>, table<number, number[]>
    local items, after = {}, {}
    local ids, at = QuestData.AllIds(), 0
    local get = QuestData.Get
    local function go()
        local began = debugprofilestop()
        while at < #ids and debugprofilestop() - began < FRAME_MILLISECONDS do
            at = at + 1
            local id = ids[at]
            for _, objective in pairs((get("Quest", id, "objectives") or {})[3] or {}) do
                put(items, objective[1], id)
            end
            local source = get("Quest", id, "sourceItemId")
            put(items, source, id)
            tools[source or 0] = true
            for _, item in ipairs(get("Quest", id, "requiredSourceItems") or {}) do
                put(items, item, id)
                tools[item] = true
            end
            put(after, id, get("Quest", id, "nextQuestInChain"))
            for _, group in ipairs(QuestData.Prerequisites(id)) do
                for _, before in ipairs(group) do
                    put(after, before, id)
                end
            end
        end
        if at < #ids then
            C_Timer.After(0, go)
        else
            local callbacks = waiting or {}
            questsOf, following, waiting = items, after, nil
            for _, callback in ipairs(callbacks) do
                callback()
            end
        end
    end
    go()
end

--- What the game itself knows about the character's quests.
---@return GFQuestState
function QuestItems.State()
    ---@param id number
    ---@return boolean
    local function isDone(id)
        local ask = C_QuestLog and C_QuestLog.IsQuestFlaggedCompleted or IsQuestFlaggedCompleted
        return ask ~= nil and ask(id) == true
    end
    ---@param id number
    ---@return boolean
    local function isOnQuest(id)
        if C_QuestLog and C_QuestLog.IsOnQuest then
            return C_QuestLog.IsOnQuest(id) == true
        end
        local index = GetQuestLogIndexByID and GetQuestLogIndexByID(id)
        return index ~= nil and index > 0
    end
    return { IsDone = isDone, IsOnQuest = isOnQuest }
end

--- All quest items in the bags, the same ones together.
---@return GFBagItem[]
function QuestItems.InBags()
    ---@type GFBagItem[], table<number, GFBagItem>
    local list, known = {}, {}
    for bag = 0, LAST_BAG do
        for slot = 1, C_Container.GetContainerNumSlots(bag) or 0 do
            local info = C_Container.GetContainerItemInfo(bag, slot)
            local id = info and info.itemID
            if id then
                local quest = C_Container.GetContainerItemQuestInfo and C_Container.GetContainerItemQuestInfo(bag, slot) or {}
                local _, _, _, slotName, _, class = C_Item.GetItemInfoInstant(id)
                local bind = select(14, C_Item.GetItemInfo(id))
                local startsQuest = quest.questID or QuestData.Get("Item", id, "startQuest")
                startsQuest = startsQuest and startsQuest > 0 and startsQuest or nil
                if class ~= KEY_CLASS and (class == QUEST_CLASS or bind == QUEST_BIND or quest.isQuestItem or startsQuest) then
                    local item = known[id]
                    if not item then
                        item = {
                            id = id, count = 0, places = {}, icon = info.iconFileID, startsQuest = startsQuest,
                            name = info.itemName or C_Item.GetItemInfo(id) or QuestData.Get("Item", id, "name") or tostring(id),
                            -- As long as the client has not loaded it, nobody knows: rather yes.
                            isUsable = C_Item.GetItemInfo(id) == nil
                                or C_Item.GetItemSpell ~= nil and C_Item.GetItemSpell(id) ~= nil,
                            isEquipment = slotName ~= nil and slotName ~= "" and slotName ~= "INVTYPE_NON_EQUIP_IGNORE",
                        }
                        known[id], list[#list + 1] = item, item
                    end
                    local count = info.stackCount or 1
                    item.count = item.count + count
                    item.places[#item.places + 1] = { bag = bag, slot = slot, count = count }
                end
            end
        end
    end
    return list
end

---@param id number
---@param state GFQuestState
---@return "log"|"done"|"open"|"repeat"|"never"
local function stateOf(id, state)
    if state.IsOnQuest(id) then
        return "log"
    elseif not QuestData.IsForPlayer(id) then
        return state.IsDone(id) and "done" or "never"
    elseif (QuestData.Get("Quest", id, "specialFlags") or 0) % 2 == 1 then
        return "repeat"
    elseif state.IsDone(id) then
        return "done"
    end
    for _, rival in ipairs(QuestData.Get("Quest", id, "exclusiveTo") or {}) do
        if state.IsDone(rival) then
            return "never"
        end
    end
    return "open"
end

--- The first quest that goes on after finished ones and is not finished itself.
---@param quests number[]
---@param state GFQuestState
---@return number|nil
local function openContinuation(quests, state)
    ---@type table<number, boolean>, number[]
    local seen, waiting = {}, {}
    for i, id in ipairs(quests) do
        seen[id], waiting[i] = true, id
    end
    local at = 0
    while at < #waiting do
        at = at + 1
        for _, id in ipairs(following[waiting[at]] or {}) do
            if not seen[id] then
                seen[id] = true
                local now = stateOf(id, state)
                if now == "log" or now == "open" then
                    return id
                elseif now == "done" then
                    waiting[#waiting + 1] = id
                end
            end
        end
    end
    return nil
end

--- Whether an item is still good for something.
---@param item GFBagItem
---@param state GFQuestState
---@return GFItemReport
function QuestItems.Judge(item, state)
    ---@param verdict GFItemVerdict
    ---@param reason string
    ---@param quests number[]|nil
    ---@return GFItemReport
    local function report(verdict, reason, quests)
        return { item = item, verdict = verdict, reason = reason, quests = quests or {} }
    end
    ---@type table<string, number[]>
    local found = { log = {}, done = {}, open = {}, ["repeat"] = {}, never = {} }
    ---@type table<number, boolean>
    local seen = {}
    for _, list in ipairs({ questsOf and questsOf[item.id] or {}, QuestData.Get("Item", item.id, "relatedQuests") or {},
        { item.startsQuest } }) do
        for _, id in ipairs(list) do
            if not seen[id] and (QuestData.Exists(id) or id == item.startsQuest) then
                seen[id] = true
                table.insert(found[stateOf(id, state)], id)
            end
        end
    end
    if #found.log > 0 then
        return report("needed", "ITEM_LOG", found.log)
    elseif item.startsQuest and tContains(found.open, item.startsQuest) then
        return report("needed", "ITEM_STARTS", { item.startsQuest })
    elseif #found.open > 0 then
        return report("needed", "ITEM_OPEN", found.open)
    elseif #found["repeat"] > 0 then
        return report("unclear", "ITEM_REPEAT", found["repeat"])
    elseif not questsOf or #found.done == 0 then
        return report("unclear", #found.never > 0 and "ITEM_NEVER" or "ITEM_UNKNOWN", found.never)
    end
    local rewards = QuestData.Get("Item", item.id, "questRewards")
    if item.isEquipment or rewards and #rewards > 0 then
        return report("unclear", "ITEM_REWARD", rewards)
    end
    local continuation = (item.isUsable or tools[item.id]) and openContinuation(found.done, state)
    if continuation then
        return report("unclear", "ITEM_CHAIN", { continuation })
    end
    return report("useless", "ITEM_DONE", found.done)
end

--- Everything in the bags with its verdict, by name.
---@return GFItemReport[]
function QuestItems.Report()
    local state = QuestItems.State()
    ---@type GFItemReport[]
    local reports = {}
    for i, item in ipairs(QuestItems.InBags()) do
        reports[i] = QuestItems.Judge(item, state)
    end
    table.sort(reports, function(a, b)
        if a.item.name ~= b.item.name then
            return a.item.name < b.item.name
        end
        return a.item.id < b.item.id
    end)
    return reports
end

--- Destroys an item for good, only on a click of the player. Everything is looked at once
--- more: the bags or the quests may have changed since the list was drawn.
---@param id number
---@return boolean
function QuestItems.Delete(id)
    if InCombatLockdown() or CursorHasItem() then
        return false
    end
    ---@type GFItemReport|nil
    local report
    for _, candidate in ipairs(QuestItems.Report()) do
        if candidate.item.id == id then
            report = candidate
        end
    end
    if not report or report.verdict ~= "useless" then
        return false
    end
    -- The client allows one deletion per click, so further stacks need another one.
    local place = report.item.places[1]
    local info = C_Container.GetContainerItemInfo(place.bag, place.slot)
    if not info or info.itemID ~= id or info.isLocked then
        return false
    end
    C_Container.PickupContainerItem(place.bag, place.slot)
    local kind, held = GetCursorInfo()
    if kind ~= "item" or held ~= id then
        ClearCursor()
        return false
    end
    DeleteCursorItem()
    return true
end
