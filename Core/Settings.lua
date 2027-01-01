local addonName, ns = ...

-- Everything a player can adjust, stored for the whole account. The settings page is
-- built from these definitions, so a new setting needs one line here and its texts.
---@class GFSettings
---@field revision number  grows with every change
local Settings = { revision = 0 }
ns.Settings = Settings

---@alias GFSettingValue boolean|number|string
---@alias GFSettingKind "switch"|"choice"|"color"|"number"|"action"

---@class GFSetting
---@field key string
---@field kind GFSettingKind
---@field default GFSettingValue
---@field choices string[]|nil
---@field min number|nil
---@field max number|nil
---@field step number|nil
---@field unit string|nil
---@field needs string|nil               other setting without which this one does nothing
---@field needsValue GFSettingValue|nil  value it must have

---@class GFSettingGroup
---@field key string  heading
---@field items GFSetting[]

---@class GFSettingTab
---@field key string
---@field groups GFSettingGroup[]

---@class GFSettingPage
---@field key string
---@field area "ways"|"windows"|"general"  heading in the list of pages
---@field groups GFSettingGroup[]  of all tabs, if it has some
---@field tabs GFSettingTab[]|nil
---@field items GFSetting[]|nil  all values of the page, filled below

---@param key string
---@param default boolean
---@return GFSetting
local function switch(key, default)
    return { key = key, kind = "switch", default = default }
end

---@param key string
---@param default number
---@param min number
---@param max number
---@param step number
---@param unit string|nil
---@return GFSetting
local function number(key, default, min, max, step, unit)
    return { key = key, kind = "number", default = default, min = min, max = max, step = step, unit = unit }
end

--- A setting that only matters while another one has a certain value.
---@param parent string
---@param item GFSetting
---@param value GFSettingValue|nil  true without
---@return GFSetting
local function under(parent, item, value)
    item.needs, item.needsValue = parent, value == nil and true or value
    return item
end

--- Not a value but something to do, offered beside the settings.
---@param key string
---@return GFSetting
local function action(key)
    return { key = key, kind = "action" }
end

-- Each page consists of groups with a heading. What would not fit on one page is split into tabs.
---@type GFSettingPage[]
Settings.PAGES = {
    { key = "route", area = "ways", tabs = {
        { key = "line", groups = {
            { key = "line", items = {
                { key = "lineStyle", kind = "choice", default = "line", choices = { "line", "dots", "sparkle" } },
                { key = "lineColor", kind = "color", default = "cyan", choices = { "cyan", "gold", "green", "pink", "white" } },
                number("lineWidth", 2.5, 2, 8, 0.5), number("lineShadow", 70, 0, 100, 5, "%"), switch("flow", true),
            } },
        } },
        { key = "later", groups = {
            { key = "later", items = { number("legsAhead", 5, 0, 8, 1), number("laterAlpha", 55, 20, 100, 5, "%") } },
        } },
        { key = "travel", groups = {
            { key = "walking", items = {
                { key = "wayStyle", kind = "choice", default = "roads", choices = { "roads", "fast" } },
            } },
            { key = "flight", items = { switch("flightAuto", false) } },
        } },
    } },
    { key = "minimap", area = "ways", groups = {
        { key = "ways", items = {
            switch("minimapRoute", true), under("minimapRoute", switch("minimapSigns", true)),
            under("minimapRoute", number("minimapSize", 100, 50, 200, 10, "%")),
            under("minimapRoute", number("minimapAlpha", 100, 20, 100, 5, "%")),
        } },
    } },
    { key = "world", area = "ways", groups = {
        { key = "ways", items = {
            switch("worldRoute", true), under("worldRoute", switch("worldSigns", true)),
            under("worldRoute", number("worldSize", 100, 50, 200, 10, "%")),
            under("worldRoute", number("worldAlpha", 100, 20, 100, 5, "%")),
        } },
    } },
    { key = "arrow", area = "ways", groups = {
        { key = "shown", items = {
            switch("arrow", true),
            under("arrow", { key = "arrowStyle", kind = "choice", default = "crystal", choices = { "crystal", "simple" } }),
            under("arrowStyle", { key = "arrowColor", kind = "choice", default = "colorDirection",
                choices = { "colorDirection", "colorPlain" } }, "simple"),
            under("arrow", switch("arrowText", true)), under("arrow", switch("arrowTime", true)),
            under("arrow", number("arrowSize", 100, 50, 200, 10, "%")),
        } },
        { key = "behaviour", items = {
            under("arrow", switch("arrowCombat", false)), under("arrow", switch("arrowLock", false)),
        } },
    } },
    { key = "tracker", area = "windows", tabs = {
        { key = "shown", groups = {
            { key = "shown", items = {
                switch("tracker", true),
                under("tracker", { key = "trackerView", kind = "choice", default = "full",
                    choices = { "full", "compact", "ultra" } }),
                under("trackerView", number("trackerList", 200, 80, 500, 10), "full"),
                under("trackerView", number("trackerNext", 2, 0, 6, 1), "compact"),
            } },
            { key = "content", items = {
                under("tracker", switch("trackerDone", true)), under("tracker", switch("trackerTimers", true)),
            } },
        } },
        { key = "size", groups = {
            { key = "size", items = {
                under("tracker", number("trackerWidth", 290, 220, 460, 10)),
                under("tracker", number("trackerSize", 100, 60, 160, 5, "%")),
                under("tracker", number("trackerText", 100, 80, 150, 5, "%")),
                under("tracker", { key = "trackerGrow", kind = "choice", default = "growUp",
                    choices = { "growDown", "growUp" } }),
                under("tracker", switch("trackerLimit", true)),
                under("trackerLimit", number("trackerMax", 500, 240, 900, 10)),
            } },
            { key = "look", items = { under("tracker", number("trackerAlpha", 85, 0, 100, 5, "%")) } },
        } },
        { key = "behaviour", groups = {
            { key = "behaviour", items = {
                under("tracker", switch("trackerDungeon", true)),
                under("tracker", switch("trackerCombat", false)), under("tracker", switch("trackerLock", false)),
            } },
        } },
    } },
    { key = "buttons", area = "windows", groups = {
        { key = "use", items = {
            switch("useButtons", true), under("useButtons", number("useButtonsSize", 100, 60, 200, 5, "%")),
            under("useButtons", switch("useButtonsLock", false)),
        } },
        { key = "target", items = {
            switch("buttons", true), under("buttons", number("buttonsSize", 100, 60, 200, 5, "%")),
            under("buttons", switch("buttonsLock", false)),
        } },
    } },
    { key = "party", area = "windows", tabs = {
        { key = "window", groups = {
            { key = "shown", items = {
                switch("partyWindow", true),
                under("partyWindow", { key = "partyView", kind = "choice", default = "full",
                    choices = { "full", "compact", "ultra" } }),
            } },
            { key = "size", items = {
                under("partyWindow", number("partySize", 100, 60, 160, 5, "%")),
                under("partyWindow", number("partyText", 100, 80, 150, 5, "%")),
                under("partyWindow", { key = "partyGrow", kind = "choice", default = "growUp",
                    choices = { "growDown", "growUp" } }),
            } },
            { key = "behaviour", items = {
                under("partyWindow", switch("partyPause", true)), under("partyWindow", switch("partyLock", false)),
            } },
        } },
        { key = "together", groups = {
            { key = "together", items = {
                switch("partyShare", true), switch("partyWait", true), switch("partyCompany", true),
                under("partyCompany", switch("partyCompanyAuto", false)),
            } },
        } },
    } },
    { key = "window", area = "windows", groups = {
        { key = "behaviour", items = {
            switch("follow", true), switch("openOnLogin", false), switch("windowCombat", false),
        } },
        { key = "look", items = { number("windowAlpha", 100, 40, 100, 5, "%"), action("windowSize") } },
    } },
    { key = "general", area = "general", groups = {
        { key = "addon", items = { switch("motion", true), switch("minimapButton", true), action("setup") } },
    } },
    { key = "notices", area = "general", groups = {
        { key = "notices", items = { switch("itemPopup", true), switch("supplies", true) } },
    } },
    { key = "others", area = "general", groups = {
        { key = "journal", items = { switch("journalRoute", true) } },
    } },
    { key = "sound", area = "general", groups = {
        { key = "sounds", items = {
            switch("sounds", true), under("sounds", switch("soundSteps", true)), under("sounds", switch("soundClicks", true)),
            under("sounds", switch("soundItems", true)),
        } },
    } },
}

---@type table<string, GFSetting>
local byKey = {}
for _, page in ipairs(Settings.PAGES) do
    page.items = {}
    if page.tabs then
        page.groups = {}
        for _, tab in ipairs(page.tabs) do
            for _, group in ipairs(tab.groups) do
                page.groups[#page.groups + 1] = group
            end
        end
    end
    for _, group in ipairs(page.groups) do
        for _, item in ipairs(group.items) do
            if item.kind ~= "action" then
                page.items[#page.items + 1] = item
                byKey[item.key] = item
            end
        end
    end
end

---@type fun()[]
local listeners = {}

---@param item GFSetting
---@param value any
---@return boolean
local function isValid(item, value)
    if type(value) ~= type(item.default) then
        return false
    elseif item.kind == "number" then
        return value >= item.min and value <= item.max
    elseif item.choices then
        for _, choice in ipairs(item.choices) do
            if choice == value then
                return true
            end
        end
        return false
    end
    return true
end

---@param key string
---@return any  the default if nothing valid is stored
function Settings.Get(key)
    local item = byKey[key]
    local stored = GuideFusionDB.settings and GuideFusionDB.settings[key]
    if isValid(item, stored) then
        return stored
    end
    return item.default
end

---@param key string
---@return boolean
function Settings.Has(key)
    return byKey[key] ~= nil
end

---@param key string
---@return GFSetting
function Settings.Item(key)
    return byKey[key]
end

local function changed()
    Settings.revision = Settings.revision + 1
    for _, listener in ipairs(listeners) do
        listener()
    end
end

---@param item GFSetting
---@param value GFSettingValue
local function store(item, value)
    if item.kind == "number" then
        local steps = math.floor((value - item.min) / item.step + 0.5)
        value = math.max(item.min, math.min(item.max, item.min + steps * item.step))
    end
    if isValid(item, value) then
        GuideFusionDB.settings = GuideFusionDB.settings or {}
        GuideFusionDB.settings[item.key] = value
    end
end

--- The switched off setting that makes this one useless right now.
---@param item GFSetting
---@return string|nil key
function Settings.Obstacle(item)
    local parent = item.needs and byKey[item.needs]
    if not parent then
        return nil
    end
    return Settings.Obstacle(parent) or Settings.Get(item.needs) ~= item.needsValue and item.needs or nil
end

---@param key string
---@param value GFSettingValue
function Settings.Set(key, value)
    store(byKey[key], value)
    changed()
end

--- Back to the original values of one page.
---@param page GFSettingPage
function Settings.Reset(page)
    for _, item in ipairs(page.items) do
        store(item, item.default)
    end
    changed()
end

---@param listener fun()
function Settings.OnChange(listener)
    listeners[#listeners + 1] = listener
end

---@alias GFSound "tab"|"switch"|"open"|"close"|"task"|"step"|"accept"|"turnin"|"back"|"finished"|"start"|"adapted"|"arrived"|"notice"|"leftover"

local SOUND_PATH = "Interface\\AddOns\\" .. addonName .. "\\Sounds\\%s.ogg"
--- Setting that turns a sound off on its own.
---@type table<GFSound, string>
local SOUND_SWITCHES = {
    tab = "soundClicks", switch = "soundClicks", open = "soundClicks", close = "soundClicks",
    task = "soundSteps", step = "soundSteps", accept = "soundSteps", turnin = "soundSteps",
    back = "soundSteps", finished = "soundSteps", leftover = "soundItems",
}

---@param name GFSound
function Settings.PlaySound(name)
    local key = SOUND_SWITCHES[name]
    if Settings.Get("sounds") and (not key or Settings.Get(key)) then
        PlaySoundFile(SOUND_PATH:format(name), "SFX")
    end
end
