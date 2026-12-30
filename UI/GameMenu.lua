local _, ns = ...

-- A button in the menu that Esc opens. The menu sorts its buttons by a number, so this one takes a place in between
-- and nothing of the game's own is moved.
---@class GFGameMenu
---@field button Button|table|nil
local GameMenu = {}
ns.GameMenu = GameMenu

local DEFAULT_TEMPLATE = "MainMenuFrameButtonTemplate"
-- Right behind the button before it, also ahead of buttons that other addons put there.
local BEHIND = 0.25
-- The gap that the menu itself leaves between its groups.
local GROUP_GAP = 20

--- The last button of the first group: the shop, or the options where there is no shop.
---@param menu table
---@return Button|table|nil
local function findNeighbour(menu)
    local pool = menu.buttonPool
    if not (pool and pool.EnumerateActive) then
        return nil
    end
    ---@type table<string, Button|table>
    local byText = {}
    for button in pool:EnumerateActive() do
        local text = button:GetText()
        if text and type(button.layoutIndex) == "number" then
            byText[text] = button
        end
    end
    return byText[BLIZZARD_STORE or ""] or byText[GAMEMENU_OPTIONS or ""]
end

local function open()
    ns.Settings.PlaySound("start")
    HideUIPanel(GameMenuFrame)
    local window = ns.MainWindow
    if not (window.frame and window.frame:IsShown()) then
        window:Toggle()
    end
end

---@param menu table
---@return Button|table
local function create(menu)
    local template = type(menu.buttonTemplate) == "string" and menu.buttonTemplate or DEFAULT_TEMPLATE
    local button = CreateFrame("Button", "GuideFusionGameMenuButton", menu, template)
    button:SetText("GuideFusion")
    button:SetScript("OnClick", open)
    return button
end

--- Runs each time the menu has made its buttons and before it puts them in order.
---@param menu table
local function place(menu)
    local neighbour = findNeighbour(menu)
    if not neighbour then
        if GameMenu.button then
            GameMenu.button:Hide()
        end
        return
    end
    local button = GameMenu.button or create(menu)
    GameMenu.button = button
    button:SetSize(neighbour:GetWidth(), neighbour:GetHeight())
    button.layoutIndex = neighbour.layoutIndex + BEHIND
    button.topPadding = GROUP_GAP
    button:Show()
end

function GameMenu.Create()
    if GameMenuFrame and type(GameMenuFrame.InitButtons) == "function" then
        hooksecurefunc(GameMenuFrame, "InitButtons", place)
    end
end
