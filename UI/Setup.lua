local _, ns = ...

local L, Theme, Settings, Pictures = ns.L, ns.Theme, ns.Settings, ns.SetupPictures

-- The first steps after the installation, one page for each: the addons, step window, group window, route and
-- arrow. Everything is a setting that takes effect at once, so nothing is lost if somebody stops halfway.
---@class GFSetup
---@field frame Frame|table|nil
---@field page number
---@field needsReload boolean  an addon was switched on
local Setup = { page = 1, needsReload = false }
ns.Setup = Setup

local WIDTH, HEIGHT = 780, 548
local PADDING, HEAD, FOOT, GAP = 28, 92, 60, 12
local ROOM = WIDTH - PADDING * 2
local BAR_HEIGHT, BAR_GAP = 3, 6
local CLOSE = 28
local LOGO, MARK, ADDON_ROOM = 38, 18, 14
-- Above whatever other addons show, but below the tooltips.
local STRATA, COVER_LEVEL, LEVEL = "FULLSCREEN_DIALOG", 500, 520
local COVER_COLOR = { 0.02, 0.02, 0.05, 0.5 }
local CHOICES = { "full", "compact", "ultra" }
local CHOICE_TOP, CHOICE_ROOM = 66, 12
local ARROW_HEIGHT, ARROW_SECONDS = 188, 7
local ARROW_YARDS = 320
local ENABLE_WIDTH = 110
local OFF_ALPHA = 0.4
-- After the login, when all addons are there. In a fight the setup waits.
-- RestedXP has its guides a moment after the login.
local LOGIN_SECONDS, COMBAT_SECONDS = 5, 5
local STATUS_WIDTH, STATUS_ICON, STATUS_GAP = 240, 12, 6

---@class GFSetupAddon
---@field key string       of its texts
---@field name string
---@field folders string[]
---@field logo string|nil  where the addon does not name a picture for the list of addons
---@field helpers string[]|nil  loaded by the others when needed, but only while switched on
---@field isRequired boolean|nil
---@type GFSetupAddon[]
local ADDONS = {
    { key = "questiedb", name = "QuestieDB", folders = { "QuestieDB" }, isRequired = true },
    { key = "restedxp", name = "RestedXP Guides", folders = { "RXPGuides" },
        logo = [[Interface\AddOns\RXPGuides\Textures\rxp_logo-64]] },
    { key = "polestar", name = "Polestar Guides", folders = { "Polestar", "Polestar_Guides" },
        helpers = { "Polestar_Guides_Alliance", "Polestar_Guides_Horde", "Polestar_QuestDB" } },
    { key = "journal", name = "DungeonJournal", folders = { "ForeverDungeonJournal" } },
}

---@alias GFAddonState "on"|"off"|"missing"|"blocked"
---@type table<GFAddonState, GFColor>
local STATE_COLORS = {
    on = Theme.colors.done, off = Theme.kinds.accept, missing = Theme.colors.muted, blocked = Theme.kinds.accept,
}

-- Reasons that a reload does not change, also with "DEP_" in front for what the addon needs. Everything else only says
-- that the addon is off, or on but cannot be loaded in the middle of the game.
---@type table<string, boolean>
local BLOCKED = {
    INTERFACE_VERSION = true, INCOMPATIBLE = true, INSECURE = true, BANNED = true, CORRUPT = true,
    EXCLUDED_FROM_BUILD = true, NO_ACTIVE_INTERFACE = true, NOT_AVAILABLE = true, DEP_MISSING = true,
}

---@param folder string
---@return GFAddonState
local function folderState(folder)
    if C_AddOns.IsAddOnLoaded(folder) then
        return "on"
    end
    local name, _, _, _, reason = C_AddOns.GetAddOnInfo(folder)
    if not name or reason == "MISSING" then
        return "missing"
    elseif reason == "DEMAND_LOADED" then
        return "on"
    end
    return reason and (BLOCKED[reason] or BLOCKED[(reason:gsub("^DEP_", ""))]) and "blocked" or "off"
end

--- The worst of its folders counts.
---@param addon GFSetupAddon
---@return GFAddonState
local function stateOf(addon)
    ---@type table<GFAddonState, boolean>
    local found = {}
    for _, folder in ipairs(addon.folders) do
        found[folderState(folder)] = true
    end
    return found.missing and "missing" or found.blocked and "blocked" or found.off and "off" or "on"
end
Setup.StateOf = stateOf

--- The addon's own picture, shown from its own folder and never copied. Nil while it is not installed.
---@param addon GFSetupAddon
---@return string|number|nil
function Setup.LogoOf(addon)
    local folder = addon.folders[1]
    if folderState(folder) == "missing" then
        return nil
    end
    local logo = C_AddOns.GetAddOnMetadata(folder, "IconTexture")
    return logo and logo ~= "" and logo or addon.logo
end
Setup.ADDONS = ADDONS

---------------------------------------------------------------------------------------------
-- Pages. Each of them builds its content once and gives back what refreshes it.

---@param page Frame|table
---@param text string
---@param top number
local function addHeading(page, text, top)
    local heading = Theme.Text(page, "small", Theme.colors.muted)
    heading:SetPoint("TOPLEFT", 0, -top)
    heading:SetText(text)
end

--- One addon: whether it is there, what it is for and why it is worth it.
---@param page Frame|table
---@param addon GFSetupAddon
---@param top number
---@param width number
---@param isBrief boolean  in the settings: no recommendation, and a word for what is loaded as well
---@return number height
---@return fun() refresh
local function addAddon(page, addon, top, width, isBrief)
    local card = CreateFrame("Frame", nil, page)
    Theme.Card(card, Theme.colors.quiet)
    card:SetPoint("TOPLEFT", 0, -top)
    local left = ADDON_ROOM + LOGO + 14
    local room = width - left - ADDON_ROOM * 2 - ENABLE_WIDTH
    -- Without a picture its first letter takes the place.
    local logo = CreateFrame("Frame", nil, card)
    logo:SetSize(LOGO, LOGO)
    logo:SetPoint("LEFT", ADDON_ROOM, 0)
    local ground = CreateFrame("Frame", nil, logo)
    ground:SetAllPoints()
    Theme.Card(ground, Theme.colors.track)
    local letter = Theme.Text(ground, "title", Theme.colors.muted)
    letter:SetPoint("CENTER")
    letter:SetText(addon.name:sub(1, 1))
    local picture = Theme.Texture(logo, "ARTWORK", nil, Theme.colors.bright)
    picture:SetAllPoints()
    local name = Theme.Text(card, "heading", Theme.colors.bright)
    name:SetPoint("TOPLEFT", left, -10)
    name:SetText(addon.name)
    ---@param text string
    ---@param color GFColor
    ---@param above FontString|table
    ---@return FontString|table
    local function addText(text, color, above)
        local line = Theme.Text(card, "note", color)
        line:SetWordWrap(true)
        line:SetWidth(room)
        line:SetPoint("TOPLEFT", above, "BOTTOMLEFT", 0, -3)
        line:SetText(text)
        return line
    end
    local use = addText(L["ADDON_" .. addon.key], Theme.colors.text, name)
    local why = not addon.isRequired and not isBrief and addText(L["ADDON_" .. addon.key .. "_WHY"], Theme.colors.accent, use) or nil
    local height = 24 + name:GetStringHeight() + use:GetStringHeight() + (why and why:GetStringHeight() + 3 or 0)
    card:SetSize(width, height)
    local state = Theme.Text(card, "note", Theme.colors.muted)
    local mark = Theme.Texture(card, "ARTWORK", Theme.Media("done"), Theme.colors.done)
    mark:SetSize(MARK, MARK)
    mark:SetPoint("RIGHT", -ADDON_ROOM, 0)
    ---@type fun()
    local refresh
    local enable = Theme.Button(card, ENABLE_WIDTH, function()
        Setup.Enable(addon)
        refresh()
    end)
    enable.SetLabel(L.ADDON_ENABLE)
    enable.SetStyle("secondary", isBrief and L.ADDON_ENABLE_LATER or L.ADDON_ENABLE_HINT)
    enable:SetPoint("RIGHT", -ADDON_ROOM, 0)
    function refresh()
        local now = stateOf(addon)
        local isWaiting = now == "off" and Setup.enabled and Setup.enabled[addon.key]
        local color = now == "missing" and addon.isRequired and Theme.alarm.accent or STATE_COLORS[isWaiting and "on" or now]
        local file = Setup.LogoOf(addon)
        picture:SetTexture(file)
        picture:SetShown(file ~= nil)
        ground:SetShown(file == nil)
        state:SetText(isWaiting and L.ADDON_WAITING or (now ~= "on" or isBrief) and L["ADDON_IS_" .. now] or "")
        state:ClearAllPoints()
        state:SetPoint("RIGHT", now == "on" and -ADDON_ROOM - MARK - 8 or -ADDON_ROOM, 0)
        state:SetTextColor(unpack(color))
        enable:SetShown(now == "off" and not isWaiting)
        state:SetShown(not enable:IsShown() and (now ~= "on" or isBrief))
        mark:SetShown(now == "on")
    end
    return height, refresh
end

--- What is installed and loaded, for the settings.
---@param page Frame|table
---@param width number
---@param top number
---@param refreshers fun()[]
---@return number bottom
function Setup.AddStates(page, width, top, refreshers)
    for _, addon in ipairs(ADDONS) do
        local height, refresh = addAddon(page, addon, top, width, true)
        refreshers[#refreshers + 1] = refresh
        top = top + height + 6
    end
    return top - 6
end

---@param page Frame|table
---@return fun()
local function buildAddons(page)
    ---@type fun()[]
    local refreshers, top = {}, 0
    for _, isRequired in ipairs({ true, false }) do
        addHeading(page, isRequired and L.ADDONS_REQUIRED or L.ADDONS_OPTIONAL, top)
        top = top + 18
        for _, addon in ipairs(ADDONS) do
            if (addon.isRequired == true) == isRequired then
                local height, refresh = addAddon(page, addon, top, ROOM, false)
                refreshers[#refreshers + 1] = refresh
                top = top + height + 6
            end
        end
        top = top + 8
    end
    local note = Theme.Text(page, "note", Theme.colors.muted)
    note:SetWordWrap(true)
    note:SetWidth(ROOM)
    note:SetPoint("TOPLEFT", 0, -top)
    return function()
        for _, refresh in ipairs(refreshers) do
            refresh()
        end
        note:SetText(stateOf(ADDONS[1]) == "on" and L.ADDONS_NOTE or L.ADDONS_REQUIRED_NOTE)
        note:SetTextColor(unpack(stateOf(ADDONS[1]) == "on" and Theme.colors.muted or Theme.alarm.accent))
    end
end

--- Three pictures side by side, a click takes one of them.
---@param page Frame|table
---@param key string  setting
---@param draw fun(parent: table, width: number, view: string): table
---@param top number
---@param height number
---@return fun()
local function addChoices(page, key, draw, top, height)
    local width = (ROOM - GAP * 2) / 3
    ---@type table<string, Button|table>
    local cards = {}
    for i, view in ipairs(CHOICES) do
        local card = CreateFrame("Button", nil, page)
        Theme.Card(card, Theme.colors.quiet)
        card:SetSize(width, height)
        card:SetPoint("TOPLEFT", (i - 1) * (width + GAP), -top)
        card.light = CreateFrame("Frame", nil, card)
        card.light:SetFrameLevel(card:GetFrameLevel())
        card.light:SetAllPoints()
        Theme.Card(card.light, Theme.colors.hover)
        card.ring = Theme.Texture(card, "ARTWORK", Theme.Media("ring"), Theme.colors.muted)
        card.ring:SetSize(14, 14)
        card.ring:SetPoint("CENTER", card, "TOPLEFT", CHOICE_ROOM + 7, -20)
        card.dot = Theme.Texture(card, "ARTWORK", Theme.Media("disc"), Theme.colors.accent)
        card.dot:SetSize(6, 6)
        card.dot:SetPoint("CENTER", card.ring)
        local name = Theme.Text(card, "heading", Theme.colors.bright)
        name:SetPoint("LEFT", card.ring, "RIGHT", 8, 0)
        name:SetText(L["CHOICE_" .. view])
        local hint = Theme.Text(card, "small", Theme.colors.text)
        hint:SetWordWrap(true)
        hint:SetWidth(width - CHOICE_ROOM * 2)
        hint:SetPoint("TOPLEFT", CHOICE_ROOM, -34)
        hint:SetText(L["SETUP_" .. key .. "_" .. view])
        local picture = draw(card, width - CHOICE_ROOM * 2, view)
        picture:SetPoint("TOPLEFT", CHOICE_ROOM, -CHOICE_TOP - (view == "ultra" and 18 or 6))
        card:SetScript("OnClick", function()
            Settings.Set(key, view)
            Settings.PlaySound("switch")
        end)
        card:SetScript("OnEnter", function() card.ring:SetVertexColor(unpack(Theme.colors.accent)) end)
        card:SetScript("OnLeave", function() Setup.Refresh() end)
        cards[view] = card
    end
    return function()
        for view, card in pairs(cards) do
            local isChosen = Settings.Get(key) == view
            card.light:SetShown(isChosen)
            card.dot:SetShown(isChosen)
            card.ring:SetVertexColor(unpack(isChosen and Theme.colors.accent or Theme.colors.muted))
            local isOff = Settings.Obstacle(Settings.Item(key)) ~= nil
            card:SetAlpha(isOff and OFF_ALPHA or 1)
            card:EnableMouse(not isOff)
        end
    end
end

---@param page Frame|table
---@return fun()
local function buildSteps(page)
    return addChoices(page, "trackerView", Pictures.Steps, 0, 340)
end

---@param page Frame|table
---@return fun()
local function buildGroup(page)
    ---@type fun()[]
    local refreshers = {}
    local card = ns.SettingsPage.NewCard(page, { Settings.Item("partyWindow") }, ROOM, refreshers)
    card:SetPoint("TOPLEFT")
    local top = card:GetHeight() + GAP
    refreshers[#refreshers + 1] = addChoices(page, "partyView", Pictures.Group, top, 290)
    return function()
        for _, refresh in ipairs(refreshers) do
            refresh()
        end
    end
end

---@param page Frame|table
---@return fun()
local function buildRoute(page)
    ---@type fun()[]
    local refreshers = {}
    local top = ns.SettingsPage.PREVIEW_HEIGHT + GAP
    refreshers[1] = ns.SettingsPage.AddPreview(page, ROOM, 0)
    local card = ns.SettingsPage.NewCard(page, {
        Settings.Item("lineStyle"), Settings.Item("lineColor"), Settings.Item("lineWidth"), Settings.Item("wayStyle"),
    }, ROOM, refreshers)
    card:SetPoint("TOPLEFT", 0, -top)
    return function()
        for _, refresh in ipairs(refreshers) do
            refresh()
        end
    end
end

--- Where the arrow of the example points: it swings around the right way, and once in a while far off.
---@param time number
---@return number radians
local function exampleTurn(time)
    local share = time % ARROW_SECONDS / ARROW_SECONDS
    return math.sin(share * 2 * math.pi) * 0.5 + math.sin(share * 4 * math.pi) * 1.1
end

---@param page Frame|table
---@return fun()
local function buildArrow(page)
    local stage = CreateFrame("Frame", nil, page)
    stage:SetPoint("TOPLEFT")
    stage:SetSize(ROOM, ARROW_HEIGHT)
    Theme.Card(stage, Theme.colors.quiet)
    local picture = CreateFrame("Frame", nil, stage)
    picture:SetSize(54, 54)
    picture:SetPoint("CENTER", 0, 24)
    picture.shadow = Theme.Texture(picture, "BACKGROUND", nil, Theme.colors.shade)
    picture.shadow:SetPoint("CENTER", 0, -2)
    picture.arrow = Theme.Texture(picture, "ARTWORK", nil, Theme.colors.accent)
    picture.arrow:SetPoint("CENTER")
    local way = Theme.Text(stage, "heading", Theme.colors.bright)
    way:SetPoint("CENTER", 0, -34)
    local goal = Theme.Text(stage, "body", Theme.colors.text)
    goal:SetPoint("CENTER", 0, -54)
    goal:SetText(L.SAMPLE_TASK)
    stage:SetScript("OnUpdate", function() ns.Arrow.Turn(picture, exampleTurn(GetTime())) end)
    ---@type fun()[]
    local refreshers = {}
    local card = ns.SettingsPage.NewCard(page, {
        Settings.Item("arrow"), Settings.Item("arrowStyle"), Settings.Item("arrowColor"),
    }, ROOM, refreshers)
    card:SetPoint("TOPLEFT", 0, -ARROW_HEIGHT - GAP)
    return function()
        for _, refresh in ipairs(refreshers) do
            refresh()
        end
        ns.Arrow.Dress(picture)
        ns.Arrow.Turn(picture, exampleTurn(GetTime()))
        local withText, withTime = Settings.Get("arrowText"), Settings.Get("arrowTime")
        way:SetText(ns.Arrow.WayText(ARROW_YARDS, withTime))
        way:SetShown(withText or withTime)
        goal:SetShown(withText)
        stage:SetAlpha(Settings.Get("arrow") and 1 or OFF_ALPHA)
    end
end

---@type { key: string, build: fun(page: table): fun() }[]
local PAGES = {
    { key = "addons", build = buildAddons }, { key = "steps", build = buildSteps }, { key = "group", build = buildGroup },
    { key = "route", build = buildRoute }, { key = "arrow", build = buildArrow },
}
Setup.PAGES = PAGES

---------------------------------------------------------------------------------------------
-- While the player chooses, all guides are read once, which the lists would otherwise do later. Nobody has to
-- wait for it: what is left when the setup closes is read then.

---@param frame Frame|table
local function addStatus(frame)
    local status = CreateFrame("Frame", nil, frame)
    status:SetSize(STATUS_WIDTH, FOOT)
    status:SetPoint("BOTTOM")
    status.text = Theme.Text(status, "note", Theme.colors.muted)
    status.icon = Theme.Texture(status, "ARTWORK", Theme.Media("done"), Theme.colors.done)
    status.icon:SetSize(STATUS_ICON, STATUS_ICON)
    status.icon:SetPoint("RIGHT", status.text, "LEFT", -STATUS_GAP, 0)
    status.bar = Theme.Bar(status, STATUS_WIDTH, BAR_HEIGHT)
    status.bar:SetPoint("CENTER", 0, -10)
    frame.status = status
end

---@param done number
---@param total number  0 without any guides
local function showStatus(done, total)
    local status = Setup.frame.status
    local isRunning = done < total
    local hasIcon = not isRunning and total > 0
    -- Sign and text together stand in the middle.
    status.text:SetPoint("CENTER", hasIcon and (STATUS_ICON + STATUS_GAP) / 2 or 0, isRunning and 5 or 0)
    status.bar:SetShown(isRunning)
    status.icon:SetShown(hasIcon)
    if isRunning then
        status.text:SetText(L.SETUP_CHECKING:format(done, total))
        status.bar:SetShare(done / total)
    elseif total > 0 then
        status.text:SetText(L.SETUP_CHECKED:format(total))
    else
        status.text:SetText(ns.QuestData.IsAvailable() and L.SETUP_NO_GUIDES or "")
    end
end

--- Reads the guides that are not known yet. An addon may bring its guides late, so each page looks again.
function Setup.Check()
    if Setup.isChecking or not Setup.frame:IsShown() then
        return
    end
    -- The towns of the other side take a while as well and are kept from then on.
    ns.Towns.Of(UnitFactionGroup("player") == "Horde" and "A" or "H")
    local refs = ns.Sources.GetGuides()
    local open = #ns.DungeonIndex.Pending(refs)
    showStatus(#refs - open, #refs)
    if open == 0 then
        return
    end
    Setup.isChecking = true
    ns.DungeonIndex.Scan(refs, function(done, pending)
        Setup.isChecking = done < pending
        showStatus(#refs - pending + done, #refs)
    end)
end

local function stopChecking()
    if Setup.isChecking then
        Setup.isChecking = false
        ns.DungeonIndex.Stop()
    end
end

---------------------------------------------------------------------------------------------
-- The window

function Setup.Create()
    local frame = CreateFrame("Frame", "GuideFusionSetup", UIParent, "BackdropTemplate")
    Setup.frame, Setup.contents, Setup.refreshers = frame, {}, {}
    frame:SetFrameStrata(STRATA)
    frame:SetFrameLevel(LEVEL)
    frame:SetSize(WIDTH, HEIGHT)
    frame:SetPoint("CENTER")
    frame:EnableMouse(true)
    -- Dims the rest of the screen and keeps clicks away from it.
    local cover = CreateFrame("Frame", nil, frame)
    cover:SetFrameStrata(STRATA)
    cover:SetFrameLevel(COVER_LEVEL)
    cover:SetAllPoints(UIParent)
    cover:EnableMouse(true)
    cover:EnableMouseWheel(true)
    cover:SetScript("OnMouseWheel", function() end)
    Theme.Texture(cover, "BACKGROUND", nil, COVER_COLOR):SetAllPoints()
    frame.cover = cover
    -- Nobody should have to fight blindly: it steps aside and comes back afterwards.
    frame:RegisterEvent("PLAYER_REGEN_DISABLED")
    frame:RegisterEvent("PLAYER_REGEN_ENABLED")
    frame:SetScript("OnEvent", function(_, event)
        if event == "PLAYER_REGEN_DISABLED" then
            Setup.isAside = frame:IsShown()
            frame:Hide()
        elseif Setup.isAside then
            Setup.isAside = false
            Setup.ShowPage(Setup.page)
            frame:Show()
        end
    end)
    Theme.Panel(frame, Theme.colors.background)
    Theme.Shadow(frame)
    Theme.Border(frame)
    local facets = Theme.Facets(frame, HEAD + 30, 1)
    facets:SetPoint("TOPLEFT", 1, -1)
    facets:SetPoint("TOPRIGHT", -1, -1)
    frame.title = Theme.Text(frame, "title", Theme.colors.bright)
    frame.title:SetPoint("TOPLEFT", PADDING, -20)
    frame.count = Theme.Text(frame, "note", Theme.colors.muted)
    frame.count:SetPoint("TOPRIGHT", -PADDING - CLOSE - 6, -24)
    frame.close = Theme.GlyphButton(frame, CLOSE, "close", function() Setup.Finish(false) end, function(tooltip)
        tooltip:SetText(L.SETUP_CLOSE)
        tooltip:AddLine(L.SETUP_SKIP_HINT, unpack(Theme.colors.text))
    end)
    frame.close:SetPoint("TOPRIGHT", -PADDING + 7, -17)
    frame.hint = Theme.Text(frame, "body", Theme.colors.text)
    frame.hint:SetPoint("TOPLEFT", PADDING, -45)
    ---@type (Texture|table)[]
    frame.marks = {}
    local width = (ROOM - BAR_GAP * (#PAGES - 1)) / #PAGES
    for i = 1, #PAGES do
        local mark = Theme.Texture(frame, "ARTWORK", nil, Theme.colors.track)
        mark:SetSize(width, BAR_HEIGHT)
        mark:SetPoint("TOPLEFT", PADDING + (i - 1) * (width + BAR_GAP), -72)
        frame.marks[i] = mark
    end
    frame.skip = Theme.Button(frame, 100, function() Setup.Finish(false) end)
    frame.skip.SetLabel(L.SETUP_SKIP)
    frame.skip.SetStyle("secondary", L.SETUP_SKIP_HINT)
    frame.skip:SetPoint("LEFT", frame, "BOTTOMLEFT", PADDING, FOOT / 2)
    frame.next = Theme.Button(frame, 100, function() Setup.Go(1) end)
    frame.next:SetPoint("RIGHT", frame, "BOTTOMRIGHT", -PADDING, FOOT / 2)
    frame.back = Theme.Button(frame, 100, function() Setup.Go(-1) end)
    frame.back.SetLabel(L.SETUP_BACK)
    frame.back.SetStyle("secondary")
    frame.back:SetPoint("RIGHT", frame.next, "LEFT", -8, 0)
    addStatus(frame)
    tinsert(UISpecialFrames, "GuideFusionSetup")
    frame:Hide()
    frame:SetScript("OnShow", function() Setup.Check() end)
    frame:SetScript("OnHide", stopChecking)
    Settings.OnChange(function()
        if frame:IsShown() then
            Setup.Refresh()
        end
    end)
end

--- The game lets no addon reload the interface, only a button of its own does. It lies unseen on "Reload", and is
--- made when it is needed: with it, the setup can neither be shown nor hidden in a fight.
---@return Button|table
local function newReload()
    local button = CreateFrame("Button", nil, Setup.frame, "SecureActionButtonTemplate")
    button:SetAllPoints(Setup.frame.next)
    button:SetFrameLevel(Setup.frame.next:GetFrameLevel() + 5)
    button:RegisterForClicks("AnyUp", "AnyDown")
    button:SetAttribute("type", "macro")
    button:SetAttribute("macrotext", "/reload")
    for _, name in ipairs({ "OnEnter", "OnLeave" }) do
        button:SetScript(name, function() Setup.frame.next:GetScript(name)() end)
    end
    button:SetScript("PreClick", Setup.MarkSeen)
    return button
end

function Setup.Refresh()
    local refresh = Setup.refreshers[Setup.page]
    if refresh then
        refresh()
    end
    local isLast = Setup.page == #PAGES
    Setup.frame.next.SetLabel(not isLast and L.SETUP_NEXT or Setup.needsReload and L.SETUP_RELOAD or L.SETUP_DONE)
    local reloads = isLast and Setup.needsReload
    if reloads and not Setup.reload then
        Setup.reload = newReload()
    end
    if Setup.reload then
        Setup.reload:SetShown(reloads)
    end
end

---@param index number
function Setup.ShowPage(index)
    local frame, page = Setup.frame, PAGES[index]
    Setup.page = index
    if not Setup.contents[index] then
        local content = CreateFrame("Frame", nil, frame)
        content:SetPoint("TOPLEFT", PADDING, -HEAD)
        content:SetSize(ROOM, HEIGHT - HEAD - FOOT)
        Setup.contents[index] = content
        Setup.refreshers[index] = page.build(content)
    end
    for i, content in pairs(Setup.contents) do
        content:SetShown(i == index)
    end
    for i, mark in ipairs(frame.marks) do
        mark:SetVertexColor(unpack(i <= index and Theme.colors.accent or Theme.colors.track))
    end
    frame.title:SetText(L["SETUP_" .. page.key])
    frame.hint:SetText(L["SETUP_" .. page.key .. "_HINT"])
    frame.count:SetText(L.SETUP_COUNT:format(index, #PAGES))
    frame.back:SetShown(index > 1)
    frame.skip:SetShown(index < #PAGES)
    Setup.Refresh()
    Setup.Check()
    ns.Motion.Fade(Setup.contents[index], 0, 1, ns.Motion.GLIDE)
end

---@param direction number
function Setup.Go(direction)
    local index = Setup.page + direction
    if index > #PAGES then
        Setup.Finish(true)
    elseif index >= 1 then
        Settings.PlaySound("tab")
        Setup.ShowPage(index)
    end
end

--- Switches an addon on. The game loads it only after a reload, which comes at the end.
---@param addon GFSetupAddon
function Setup.Enable(addon)
    for _, folders in ipairs({ addon.folders, addon.helpers or {} }) do
        for _, folder in ipairs(folders) do
            if folderState(folder) ~= "missing" then
                C_AddOns.EnableAddOn(folder)
            end
        end
    end
    Setup.enabled = Setup.enabled or {}
    Setup.enabled[addon.key], Setup.needsReload = true, true
    Settings.PlaySound("switch")
    if Setup.frame then
        Setup.Refresh()
    end
end

--- The window takes the whole screen, so in a fight it comes only afterwards.
function Setup.Open()
    if not Setup.frame then
        Setup.Create()
    end
    local window = ns.MainWindow.frame
    if window and window:IsShown() then
        window:Hide()
    end
    Setup.page, Setup.isAside = 1, InCombatLockdown()
    if not Setup.isAside then
        Setup.ShowPage(1)
        Settings.PlaySound("open")
        Setup.frame:Show()
    end
end

-- Stored once the setup was finished or closed. 0.35.0 stored "done" also for those who never saw it.
---@type string
local SEEN = "seen"

function Setup.MarkSeen()
    GuideFusionDB.setup = SEEN
end

--- Closes the setup, which then does not come by itself any more.
--- An addon switched on before that loads with the next start of the interface.
---@param isDone boolean  to its end, otherwise skipped or closed
function Setup.Finish(isDone)
    Setup.MarkSeen()
    Setup.frame:Hide()
    if isDone then
        ns.MainWindow:OpenStart()
    else
        Settings.PlaySound("close")
    end
end

--- Everyone sees it once, also who has used GuideFusion before.
---@return boolean
function Setup.IsWanted()
    return GuideFusionDB.setup ~= SEEN
end

local function openWhenCalm()
    if not Setup.IsWanted() or Setup.frame and Setup.frame:IsShown() then
        return
    elseif InCombatLockdown() then
        C_Timer.After(COMBAT_SECONDS, openWhenCalm)
    else
        Setup.Open()
    end
end

function Setup.OnLogin()
    if Setup.IsWanted() then
        C_Timer.After(LOGIN_SECONDS, openWhenCalm)
    end
end
