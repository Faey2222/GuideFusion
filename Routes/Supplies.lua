local _, ns = ...

local L, Services, QuestData, Settings, Trip = ns.L, ns.Services, ns.QuestData, ns.Settings, ns.Trip

-- Where the guide leads past merchants anyway, it says what is worth doing there: sell, repair,
-- buy arrows. Only what the character needs and somebody there offers. Silent otherwise.
---@class GFSupplies
local Supplies = {}
ns.Supplies = Supplies

local LOOK_SECONDS = 3
local CAMP_YARDS = 80          -- the goal, the player and the merchants are this close
local SAME_CAMP_YARDS, AGAIN_SECONDS = 300, 20 * 60
local SHOWN_SECONDS = 15
local MANY_GREYS, FEW_SLOTS = 5, 5
local WORN = 0.5
local FEW_SHOTS, FEW_MEALS = 400, 5
local AMMO_SLOT, RANGED_SLOT, LAST_SLOT = 0, 18, 18
local WEAPON_CLASS = 2
local TIERS_BACK = 1           -- somebody who sells what was good a few levels ago will do

---@alias GFWare "arrows"|"bullets"|"drink"|"food"

-- What the merchants sell, by the level needed. The first of each names the spell of its kind.
---@type table<GFWare, { level: number, ids: number[] }[]>
local WARES = {
    arrows = { { level = 1, ids = { 2512 } }, { level = 10, ids = { 2515 } }, { level = 25, ids = { 3030 } }, { level = 40, ids = { 11285 } } },
    bullets = { { level = 1, ids = { 2516 } }, { level = 10, ids = { 2519 } }, { level = 25, ids = { 3033 } }, { level = 40, ids = { 11284 } } },
    drink = {
        { level = 1, ids = { 159 } }, { level = 5, ids = { 1179 } }, { level = 15, ids = { 1205 } },
        { level = 25, ids = { 1708 } }, { level = 35, ids = { 1645 } }, { level = 45, ids = { 8766 } },
    },
    food = {
        { level = 1, ids = { 117, 4540, 4536, 2070, 4604 } }, { level = 5, ids = { 2287, 4541, 4537, 414, 4605 } },
        { level = 15, ids = { 3770, 4542, 4538, 422, 4606 } }, { level = 25, ids = { 3771, 4544, 4539, 1707, 4607 } },
        { level = 35, ids = { 4599, 4601, 4602, 3927, 4608 } }, { level = 45, ids = { 8952, 8950, 8953, 8932, 8948 } },
    },
}
-- Kind of weapon -> what it shoots
---@type table<number, GFWare>
local AMMO = { [2] = "arrows", [3] = "bullets", [18] = "arrows" }
-- Mages make their own.
---@type table<string, GFWare>
local MEALS = {
    WARRIOR = "food", ROGUE = "food", PRIEST = "drink", SHAMAN = "drink", WARLOCK = "drink", PALADIN = "drink",
    DRUID = "drink", HUNTER = "drink",
}

---@class GFSupplyNeed
---@field kind "sell"|"repair"|GFWare
---@field text string
---@field isMinor boolean  not worth a word of its own

---@class GFMerchant
---@field id number
---@field node GFNode
---@field repairs boolean

---@type GFNode|nil  the goal the merchants were looked up for
local campOf
---@type GFMerchant[]|nil  nil while they are being looked up
local merchants
---@type { point: GFPathPoint, at: number }[]  where it has been said, or a merchant was visited
local visited = {}

---@param bag number
---@return number greys
---@return number free
local function readBag(bag)
    local greys = 0
    for slot = 1, C_Container.GetContainerNumSlots(bag) or 0 do
        local info = C_Container.GetContainerItemInfo(bag, slot)
        if info and ns.Plain(info.quality) == 0 and not info.hasNoValue then
            greys = greys + 1
        end
    end
    local free, family = C_Container.GetContainerNumFreeSlots(bag)
    -- Nothing but arrows fits into a quiver.
    return greys, (family or 0) == 0 and ns.Plain(free) or 0
end

---@return GFSupplyNeed|nil
local function sellNeed()
    local greys, free = 0, 0
    for bag = 0, NUM_BAG_SLOTS or 4 do
        local more, room = readBag(bag)
        greys, free = greys + more, free + room
    end
    if greys < MANY_GREYS and (free > FEW_SLOTS or greys == 0) then
        return nil
    end
    return { kind = "sell", text = (free <= FEW_SLOTS and L.SUPPLY_SELL_FULL or L.SUPPLY_SELL):format(greys), isMinor = false }
end

---@return GFSupplyNeed|nil
local function repairNeed()
    local worst = 1
    for slot = 1, LAST_SLOT do
        local left, whole = GetInventoryItemDurability(slot)
        left, whole = ns.Plain(left), ns.Plain(whole)
        if left and whole and whole > 0 then
            worst = math.min(worst, left / whole)
        end
    end
    return worst < WORN and { kind = "repair", text = L.SUPPLY_REPAIR:format(math.floor(worst * 100)), isMinor = false } or nil
end

--- Only hunters live from it.
---@param class string
---@return GFSupplyNeed|nil
local function ammoNeed(class)
    local weapon = class == "HUNTER" and ns.Plain(GetInventoryItemID("player", RANGED_SLOT))
    if not weapon then
        return nil
    end
    local _, _, _, _, _, itemClass, subclass = C_Item.GetItemInfoInstant(weapon)
    local ware = itemClass == WEAPON_CLASS and AMMO[subclass]
    if not ware then
        return nil
    end
    local loaded = ns.Plain(GetInventoryItemID("player", AMMO_SLOT))
    local count = loaded and ns.Plain(C_Item.GetItemCount(loaded)) or 0
    return count < FEW_SHOTS and { kind = ware, text = L["SUPPLY_" .. ware]:format(count), isMinor = false } or nil
end

--- Counts everything that works like the merchants' food, also what was cooked or conjured.
---@param class string
---@return GFSupplyNeed|nil
local function mealNeed(class)
    local ware = MEALS[class]
    local spell = ware and C_Item.GetItemSpell(WARES[ware][1].ids[1])
    if not spell then
        return nil -- not loaded yet, or a mage
    end
    local count = 0
    for bag = 0, NUM_BAG_SLOTS or 4 do
        for slot = 1, C_Container.GetContainerNumSlots(bag) or 0 do
            local info = C_Container.GetContainerItemInfo(bag, slot)
            if info and info.itemID and C_Item.GetItemSpell(info.itemID) == spell then
                count = count + (ns.Plain(info.stackCount) or 1)
            end
        end
    end
    return count < FEW_MEALS and { kind = ware, text = L["SUPPLY_" .. ware]:format(count), isMinor = true } or nil
end

--- What the character could do at a merchant, the most important first.
---@return GFSupplyNeed[]
function Supplies.Needs()
    local _, class = UnitClass("player")
    ---@type GFSupplyNeed[]
    local needs = {}
    for _, read in ipairs({ sellNeed, repairNeed, ammoNeed, mealNeed }) do
        needs[#needs + 1] = read(class)
    end
    return needs
end

--- Who sells something that is good enough for the character's level.
---@param ware GFWare
---@return table<number, boolean>
local function sellersOf(ware)
    local level, best = UnitLevel("player"), 1
    for i, tier in ipairs(WARES[ware]) do
        best = tier.level <= level and i or best
    end
    ---@type table<number, boolean>
    local sellers = {}
    for i = math.max(1, best - TIERS_BACK), best do
        for _, id in ipairs(WARES[ware][i].ids) do
            for _, npc in ipairs(QuestData.Get("Item", id, "vendors") or {}) do
                sellers[npc] = true
            end
        end
    end
    return sellers
end

--- What somebody here can help with, and who helps with most of it. The nearest one of several.
---@param needs GFSupplyNeed[]
---@param camp GFMerchant[]
---@param player GFPathPoint
---@return GFSupplyNeed[]
---@return GFNode|nil
function Supplies.Match(needs, camp, player)
    ---@type GFSupplyNeed[]
    local met = {}
    ---@type table<number, number>
    local helps = {}
    for _, need in ipairs(needs) do
        local sellers = WARES[need.kind] and sellersOf(need.kind)
        local isMet = false
        for i, merchant in ipairs(camp) do
            if need.kind == "sell" or need.kind == "repair" and merchant.repairs or sellers and sellers[merchant.id] then
                isMet, helps[i] = true, (helps[i] or 0) + 1
            end
        end
        met[#met + 1] = isMet and need or nil
    end
    ---@type GFNode|nil
    local best
    local bestHelp, bestYards = 0, math.huge
    for i, merchant in ipairs(camp) do
        local help, yards = helps[i] or 0, ns.Journey.Distance(player, merchant.node) or math.huge
        if help > bestHelp or help == bestHelp and help > 0 and yards < bestYards then
            best, bestHelp, bestYards = merchant.node, help, yards
        end
    end
    return met, best
end

---@param player GFPathPoint
---@return boolean
local function wasHere(player)
    for i = #visited, 1, -1 do
        local yards = ns.Journey.Distance(player, visited[i].point)
        if GetTime() - visited[i].at > AGAIN_SECONDS then
            table.remove(visited, i)
        elseif yards and yards < SAME_CAMP_YARDS then
            return true
        end
    end
    return false
end

--- Nothing more is said about this place for a while.
---@param player GFPathPoint
local function remember(player)
    visited[#visited + 1] = { point = player, at = GetTime() }
end

--- The merchants around a goal of the guide. They are looked up once for each goal.
---@param goal GFNode
---@return GFMerchant[]|nil
local function campAt(goal)
    if campOf ~= goal then
        campOf, merchants = goal, nil
        Services.Near(goal, CAMP_YARDS, function(found)
            if campOf == goal then
                merchants = found
            end
        end)
    end
    return merchants
end

---@return boolean
local function isBusy()
    return InCombatLockdown() or ns.Plain(UnitOnTaxi("player")) == true or UnitIsDeadOrGhost("player") == true
        or ns.StepWindow.isSmall or ns.Notice.frame ~= nil and ns.Notice.frame:IsShown()
end

--- Looks whether the guide has just led to merchants the character has something to do with.
function Supplies.Look()
    if not Settings.Get("supplies") or not QuestData.IsAvailable() or isBusy() then
        return
    end
    local goal, player = Trip.OwnGoal(), Trip.PlayerPoint()
    local yards = goal and goal.wx and player and ns.Journey.Distance(player, goal)
    if not (goal and player and yards) or yards > CAMP_YARDS or wasHere(player) then
        return
    end
    local camp = campAt(goal)
    if not camp or #camp == 0 then
        return
    end
    local needs, merchant = Supplies.Match(Supplies.Needs(), camp, player)
    ---@type string[]
    local lines = {}
    local isWorthIt = false
    for _, need in ipairs(needs) do
        lines[#lines + 1], isWorthIt = need.text, isWorthIt or not need.isMinor
    end
    if not (isWorthIt and merchant) then
        return
    end
    remember(player)
    ns.Notice.Tell("bag", L.SUPPLY_TITLE, table.concat(lines, "\n"), L.SUPPLY_LEAD, function()
        ns.TargetMenu.LeadTo(merchant, L.SERVICE_vendor)
    end)
    ns.Notice.Stay(SHOWN_SECONDS)
    Supplies.isShown = true
end

--- Whoever stands at a merchant needs no reminder.
function Supplies.OnMerchant()
    local player = Trip.PlayerPoint()
    if player and not wasHere(player) then
        remember(player)
    end
    if Supplies.isShown and ns.Notice.frame and ns.Notice.frame.lines[1]:GetText() == L.SUPPLY_TITLE then
        ns.Notice.frame:Hide()
    end
    Supplies.isShown = false
end

local events = CreateFrame("Frame")
events:RegisterEvent("PLAYER_LOGIN")
events:RegisterEvent("MERCHANT_SHOW")
events:SetScript("OnEvent", function(_, event)
    if event == "MERCHANT_SHOW" then
        Supplies.OnMerchant()
        return
    end
    -- The client loads what an item does only when it is asked to.
    for _, ware in pairs({ WARES.drink, WARES.food }) do
        if C_Item.RequestLoadItemDataByID then
            C_Item.RequestLoadItemDataByID(ware[1].ids[1])
        end
    end
    C_Timer.NewTicker(LOOK_SECONDS, Supplies.Look)
end)
