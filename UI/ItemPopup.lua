local _, ns = ...

local L, Theme, Motion, Settings, Floating = ns.L, ns.Theme, ns.Motion, ns.Settings, ns.Floating
local QuestItems, QuestData = ns.QuestItems, ns.QuestData

-- Speaks up when a quest item in the bags is good for nothing any more: delete or keep it.
-- What is kept is remembered for the character and never asked about again. Closed
-- without an answer, it asks again a few minutes later.
---@class GFItemPopup
---@field frame Frame|table|nil
---@field report GFItemReport|nil  the item shown
local ItemPopup = {}
ns.ItemPopup = ItemPopup

local WIDTH, PADDING, ICON, GAP, BUTTON_WIDTH = 340, 18, 40, 12, 120
local CLOSE_SIZE = 22
local MAX_QUESTS = 3
local SNOOZE_SECONDS = 7 * 60
-- A quest handed in counts as done a moment before the client takes its items away.
local SETTLE_SECONDS, LOGIN_SECONDS, DELETE_SECONDS = 3, 10, 0.5
-- Clicks meant for something else, or the second half of a double click, must not count.
local GUARD_SECONDS = 0.6

---@type table<number, boolean>  items that were announced with a sound
local announced = {}
---@type table<number, number>  item -> when to ask again
local snoozed = {}
-- Just deleted: the client needs a moment to take them out of the bags, nobody has to wait for that.
---@type table<string, number>  place in the bags -> how long it does not count
local deleted = {}
local token, readyAt = 0, 0

---@return table<number, boolean>
local function keptItems()
    GuideFusionRoutes = GuideFusionRoutes or {}
    GuideFusionRoutes.keptItems = GuideFusionRoutes.keptItems or {}
    return GuideFusionRoutes.keptItems
end

---@return boolean
local function isReady()
    return GetTime() >= readyAt
end

local function create()
    local frame = CreateFrame("Frame", "GuideFusionItemPopup", UIParent, "BackdropTemplate")
    ItemPopup.frame = frame
    frame:SetFrameStrata("DIALOG")
    frame:SetSize(WIDTH, 200)
    Theme.Panel(frame, Theme.colors.background)
    Theme.Shadow(frame)
    Theme.Border(frame)
    local facets = Theme.Facets(frame, 64, 0.4)
    facets:SetPoint("TOPLEFT", 1, -1)
    facets:SetPoint("TOPRIGHT", -1, -1)
    frame.growsDown = true
    Floating.Attach(frame, "itemPopup", { "CENTER", 0, 140 })
    frame:SetScript("OnHide", Floating.Drop) -- a fight may close it while it is dragged

    frame.title = Theme.Text(frame, "small", Theme.colors.accent)
    frame.title:SetPoint("TOPLEFT", PADDING, -PADDING)
    frame.title:SetText(L.ITEM_POPUP)
    frame.more = Theme.Text(frame, "small", Theme.colors.muted)
    frame.close = Theme.GlyphButton(frame, CLOSE_SIZE, "close", function() ItemPopup.Snooze() end,
        function(tooltip) tooltip:SetText(L.ITEM_POPUP_LATER) end)
    frame.close:SetPoint("TOPRIGHT", -10, -12)
    frame.more:SetPoint("TOPRIGHT", -10 - CLOSE_SIZE - 8, -PADDING)

    frame.picture = CreateFrame("Frame", nil, frame)
    frame.picture:SetSize(ICON, ICON)
    frame.picture:SetPoint("TOPLEFT", PADDING, -PADDING - 24)
    frame.icon = Theme.Texture(frame.picture, "ARTWORK", nil, Theme.colors.bright)
    frame.icon:SetAllPoints()
    frame.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    frame.picture:EnableMouse(true)
    frame.picture:SetScript("OnEnter", function()
        local place = ItemPopup.report and ItemPopup.report.item.places[1]
        if place then
            GameTooltip:SetOwner(frame.picture, "ANCHOR_LEFT")
            GameTooltip:SetBagItem(place.bag, place.slot)
            GameTooltip:Show()
        end
    end)
    frame.picture:SetScript("OnLeave", function() GameTooltip:Hide() end)

    local textWidth = WIDTH - PADDING * 2 - ICON - GAP
    frame.name = Theme.Text(frame, "heading", Theme.colors.bright)
    frame.name:SetPoint("TOPLEFT", frame.picture, "TOPRIGHT", GAP, 0)
    frame.name:SetWidth(textWidth)
    frame.name:SetJustifyH("LEFT")
    frame.name:SetWordWrap(true)
    frame.reason = Theme.Text(frame, "body", Theme.colors.text)
    frame.reason:SetPoint("TOPLEFT", frame.name, "BOTTOMLEFT", 0, -6)
    frame.reason:SetWidth(textWidth)
    frame.reason:SetJustifyH("LEFT")
    frame.reason:SetWordWrap(true)

    frame.delete = Theme.Button(frame, BUTTON_WIDTH, function() ItemPopup.Delete() end)
    frame.delete.SetLabel(L.ITEM_POPUP_DELETE)
    frame.delete.SetStyle("secondary", L.ITEM_POPUP_DELETE_HINT)
    frame.delete:SetPoint("BOTTOMLEFT", PADDING, PADDING)
    frame.keep = Theme.Button(frame, BUTTON_WIDTH, function() ItemPopup.Keep() end)
    frame.keep.SetLabel(L.ITEM_POPUP_KEEP)
    frame.keep.SetStyle("primary", L.ITEM_POPUP_KEEP_HINT)
    frame.keep:SetPoint("LEFT", frame.delete, "RIGHT", 8, 0)
    frame:Hide()
end

---@param report GFItemReport
---@param others number  further items waiting
local function show(report, others)
    if not ItemPopup.frame then
        create()
    end
    local frame, item = ItemPopup.frame, report.item
    local isNew = not ItemPopup.report or ItemPopup.report.item.id ~= item.id
    ItemPopup.report = report
    local amount = item.places[1].count
    frame.name:SetText((amount > 1 and amount .. "x " or "") .. item.name)
    frame.icon:SetTexture(item.icon)
    frame.more:SetText(others > 0 and L.ITEM_POPUP_MORE:format(others) or "")
    local lines = { L[report.reason] }
    for i, id in ipairs(report.quests) do
        if i > MAX_QUESTS then
            lines[#lines + 1] = L.AND_MORE:format(#report.quests - MAX_QUESTS)
            break
        end
        lines[#lines + 1] = QuestData.Name(id) or tostring(id)
    end
    if report.note then
        lines[#lines + 1] = "\n" .. L[report.note]
    end
    frame.reason:SetText(table.concat(lines, "\n"))
    local text = frame.name:GetStringHeight() + 6 + frame.reason:GetStringHeight()
    frame:SetHeight(PADDING * 3 + 24 + math.max(ICON, text) + frame.keep:GetHeight())

    if isNew or not frame:IsShown() then
        readyAt = GetTime() + GUARD_SECONDS
    end
    if not frame:IsShown() then
        frame:Show()
        Motion.Fade(frame, 0, 1)
        if not announced[item.id] then
            Settings.PlaySound("leftover")
        end
    end
    announced[item.id] = true
end

function ItemPopup.Hide()
    ItemPopup.report = nil
    if ItemPopup.frame then
        ItemPopup.frame:Hide()
    end
end

--- The items that can go and were neither kept nor put off.
---@return GFItemReport[]
local function openReports()
    local kept, now = keptItems(), GetTime()
    ---@type GFItemReport[]
    local open = {}
    for _, report in ipairs(QuestItems.Report()) do
        local id = report.item.id
        if snoozed[id] and now >= snoozed[id] then
            snoozed[id], announced[id] = nil, nil -- asks again, with the sound
        end
        local places = report.item.places
        for i = #places, 1, -1 do
            if now < (deleted[places[i].bag .. ":" .. places[i].slot] or 0) then
                table.remove(places, i)
            end
        end
        if report.verdict == "useless" and not kept[id] and not snoozed[id] and #places > 0 then
            open[#open + 1] = report
        end
    end
    return open
end

--- Looks through the bags and shows the first item that can go, or nothing.
function ItemPopup.Check()
    if not Settings.Get("itemPopup") or InCombatLockdown() or not QuestData.IsAvailable() then
        ItemPopup.Hide()
        return
    elseif not QuestItems.IsReady() then
        if #QuestItems.InBags() > 0 then
            QuestItems.Prepare(ItemPopup.Check)
        end
        return
    end
    local open = openReports()
    ---@type GFItemReport|nil
    local current
    for _, report in ipairs(open) do
        if ItemPopup.report and ItemPopup.report.item.id == report.item.id then
            current = report
        end
    end
    if #open == 0 then
        ItemPopup.Hide()
    else
        show(current or open[1], #open - 1)
    end
end

--- Looks again once nothing has changed for a while.
---@param seconds number
function ItemPopup.Queue(seconds)
    token = token + 1
    local current = token
    C_Timer.After(seconds, function()
        if current == token then
            ItemPopup.Check()
        end
    end)
end

--- Destroys the shown stack. The popup itself was the question.
function ItemPopup.Delete()
    local report = ItemPopup.report
    if not report or not isReady() then
        return
    end
    readyAt = GetTime() + DELETE_SECONDS + GUARD_SECONDS
    local place = report.item.places[1]
    if QuestItems.Delete(report.item.id) then
        deleted[place.bag .. ":" .. place.slot] = GetTime() + SETTLE_SECONDS
        ItemPopup.Check() -- on to the next one, or closed
        ItemPopup.Queue(SETTLE_SECONDS + DELETE_SECONDS) -- should it still be there
    else
        ItemPopup.frame.reason:SetText(L.ITEM_DELETE_FAILED)
        Settings.PlaySound("notice")
        ItemPopup.Queue(SETTLE_SECONDS)
    end
end

function ItemPopup.Keep()
    local report = ItemPopup.report
    if report and isReady() then
        keptItems()[report.item.id] = true
        ItemPopup.Check()
    end
end

--- Closes without an answer. That goes for the waiting items too, or the next one would
--- pop up at once.
function ItemPopup.Snooze()
    local due = GetTime() + SNOOZE_SECONDS
    if ItemPopup.report then
        snoozed[ItemPopup.report.item.id] = due
    end
    for _, report in ipairs(openReports()) do
        snoozed[report.item.id] = due
    end
    ItemPopup.Hide()
    -- In combat the check does nothing, the one after the fight makes up for it.
    C_Timer.After(SNOOZE_SECONDS + 1, ItemPopup.Check)
end

local events = CreateFrame("Frame")
for _, event in ipairs({ "PLAYER_ENTERING_WORLD", "BAG_UPDATE_DELAYED", "QUEST_TURNED_IN", "QUEST_LOG_UPDATE",
    "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED" }) do
    events:RegisterEvent(event)
end
events:SetScript("OnEvent", function(_, event)
    if event == "PLAYER_REGEN_DISABLED" then
        ItemPopup.Hide()
    else
        if event == "BAG_UPDATE_DELAYED" then
            wipe(deleted) -- the bags are up to date again
        end
        ItemPopup.Queue(event == "PLAYER_ENTERING_WORLD" and LOGIN_SECONDS or SETTLE_SECONDS)
    end
end)
Settings.OnChange(function()
    if Settings.Get("itemPopup") ~= ItemPopup.wasOn then
        ItemPopup.wasOn = Settings.Get("itemPopup")
        ItemPopup.Queue(DELETE_SECONDS)
    end
end)
