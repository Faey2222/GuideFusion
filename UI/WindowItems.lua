local _, ns = ...

local L, Theme, QuestItems, QuestData = ns.L, ns.Theme, ns.QuestItems, ns.QuestData
local Window = ns.MainWindow

-- The page for the quest items in the bags: what can go, what is needed, what is unclear.

---@class GFItemCategory
---@field key GFItemVerdict
---@field icon string
local CATEGORIES = {
    { key = "useless", icon = "bag" },
    { key = "needed", icon = "done" },
    { key = "unclear", icon = "more" },
}
local REFRESH_SECONDS = 0.3
local ITEM_ICON = "|T%s:28:28:0:0:64:64:5:59:5:59|t"

---@param text string
---@param color GFColor
---@return string
local function colored(text, color)
    return ("|cff%02x%02x%02x%s|r"):format(color[1] * 255, color[2] * 255, color[3] * 255, text)
end

---@return GFItemReport|nil
function Window:PickedItem()
    for _, report in ipairs(self.mode == "items" and self.itemReports or {}) do
        if report.item.id == self.itemId then
            return report
        end
    end
    return nil
end

--- What the right column says about the picked item.
---@return string
function Window:ItemText()
    local report = self:PickedItem()
    if not report then
        return L.ITEMS_ABOUT
    end
    local lines = {}
    if report.item.icon then
        lines[1] = ITEM_ICON:format(report.item.icon) .. "\n"
    end
    lines[#lines + 1] = colored(report.item.name, Theme.colors.bright)
    lines[#lines + 1] = "\n" .. L[report.reason]
    for i, id in ipairs(report.quests) do
        if i > 6 then
            lines[#lines + 1] = L.AND_MORE:format(#report.quests - 6)
            break
        end
        lines[#lines + 1] = colored(QuestData.Name(id) or tostring(id), Theme.colors.accent)
    end
    if report.note then
        lines[#lines + 1] = "\n" .. colored(L[report.note], Theme.kinds.accept)
    end
    return table.concat(lines, "\n")
end

--- The quest items in the bags.
function Window:ShowItems()
    self.mode = "items"
    if QuestData.IsAvailable() and not QuestItems.IsReady() then
        self.itemReports = {}
        self.side:SetRows({}, "items")
        self:SetPage(L.ITEMS_TITLE, "")
        self:RefreshControls()
        self.list:SetRows({ { text = L.IDEAL_QUESTS, isHint = true } }, "items")
        QuestItems.Prepare(function()
            if self.mode == "items" and self.frame:IsShown() then
                self:ShowItems()
            end
        end)
        return
    end
    self.itemReports = QuestItems.Report()
    ---@type table<GFItemVerdict, GFItemReport[]>
    local sorted = { useless = {}, needed = {}, unclear = {} }
    for _, report in ipairs(self.itemReports) do
        table.insert(sorted[report.verdict], report)
    end
    local shown = self.itemCategory
    ---@type GFListRow[]
    local side = {}
    for _, category in ipairs(CATEGORIES) do
        local key, isSelected = category.key, category.key == shown
        side[#side + 1] = {
            text = L["ITEMS_" .. key], icon = category.icon, isSelected = isSelected, tail = tostring(#sorted[key]),
            iconColor = isSelected and Theme.colors.accent or Theme.colors.text,
            onClick = function()
                self.itemCategory, self.itemId = key, nil
                self:ShowItems()
                self.list:ScrollTo(0)
            end,
        }
    end
    self.side:SetRows(side, "items")

    ---@type GFListRow[]
    local rows = {}
    local isPicked = false
    for _, report in ipairs(sorted[shown]) do
        local item = report.item
        isPicked = isPicked or item.id == self.itemId
    end
    if not isPicked then
        self.itemId = sorted[shown][1] and sorted[shown][1].item.id
    end
    for _, report in ipairs(sorted[shown]) do
        local item = report.item
        rows[#rows + 1] = {
            text = item.name, picture = item.icon, tail = item.count > 1 and tostring(item.count) or nil,
            isSelected = item.id == self.itemId,
            onClick = function()
                self.itemId = item.id
                self:ShowItems()
            end,
        }
    end
    if #rows == 0 then
        rows[1] = { text = L["ITEMS_NONE_" .. shown], isHint = true }
    end
    if not QuestData.IsAvailable() then
        rows[#rows + 1] = { text = L.ITEMS_NEED_DATA, isHint = true }
    end
    local count = #sorted[shown]
    self:SetPage(L["ITEMS_" .. shown], count == 1 and L.ITEMS_COUNT_ONE or L.ITEMS_COUNT:format(count))
    self:RefreshControls()
    self.list:SetRows(rows, "items:" .. shown)
end

--- Asks once more, then destroys the picked item.
function Window:DeleteItem()
    local report = self:PickedItem()
    if not report or report.verdict ~= "useless" then
        return
    end
    local item = report.item
    local amount = item.places[1].count
    self.menu:Show({
        { text = L.ITEM_DELETE_SURE:format((amount > 1 and amount .. "x " or "") .. item.name), color = Theme.colors.bright },
        {
            text = L.ITEM_DELETE_NOW, color = Theme.kinds.complete,
            onClick = function()
                if QuestItems.Delete(item.id) then
                    self:QueueItems()
                else
                    self:ShowItems()
                    self:Complain(L.ITEM_DELETE_FAILED)
                end
            end,
        },
    })
end

--- Bags and quests change in bursts, one look afterwards is enough.
function Window:QueueItems()
    if self.areItemsQueued then
        return
    end
    self.areItemsQueued = true
    C_Timer.After(REFRESH_SECONDS, function()
        self.areItemsQueued = false
        if self.mode == "items" and self.frame:IsShown() then
            self:ShowItems()
        end
    end)
end

local events = CreateFrame("Frame")
for _, event in ipairs({ "BAG_UPDATE_DELAYED", "QUEST_LOG_UPDATE" }) do
    events:RegisterEvent(event)
end
events:SetScript("OnEvent", function()
    if Window.mode == "items" and Window.frame and Window.frame:IsShown() then
        Window:QueueItems()
    end
end)
