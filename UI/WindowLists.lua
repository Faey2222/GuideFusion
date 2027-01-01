local _, ns = ...

local L, Theme, Journey, Sources = ns.L, ns.Theme, ns.Journey, ns.Sources
local DungeonIndex, Routes, Advisor, Adapter = ns.DungeonIndex, ns.Routes, ns.Advisor, ns.RouteAdapter
local Settings, Progress, Favorites, Origins = ns.Settings, ns.Progress, ns.Favorites, ns.Origins

-- What the lists of the window show: categories, guides, dungeons, steps and settings.
---@class GFMainWindow
local Window = ns.MainWindow

---@class GFScanState
---@field done number
---@field total number
---@field name string  guide being read

local PADDING, STEP_INDENT, GROUP_INDENT = 16, 14, 16
local MAX_RECOMMENDED, MAX_OF_SOURCE = 12, 6 -- of one addon alone, and of each of several
-- The running guide below the categories, and the line above it while guides are read.
local CURRENT_HEIGHT, PROGRESS_HEIGHT = 84, 36
local BAR_HEIGHT = 3

---@class GFCategory
---@field key "recommended"|"ideal"|"favorites"|"all"|"own"|"yes"|"no"
---@field icon string
---@field text string
---@type GFCategory[]
local CATEGORIES = {
    { key = "recommended", icon = "gem", text = L.CATEGORY_recommended },
    { key = "ideal", icon = "plus", text = L.CATEGORY_ideal },
    { key = "favorites", icon = "star", text = L.FAVORITES },
    { key = "own", icon = "route", text = L.OWN_ROUTES },
    { key = "all", icon = "book", text = L.ALL_GUIDES },
    { key = "yes", icon = "dungeon", text = L.WITH_DUNGEONS },
    { key = "no", icon = "land", text = L.WITHOUT_DUNGEONS },
}
---@type table<string, string>
local PAGE_ICONS = {
    route = "route", minimap = "compass", world = "chart", arrow = "traveller", tracker = "steps",
    buttons = "keys", party = "people", window = "sidebar", general = "gear", notices = "alert",
    others = "branch", sound = "speaker",
}
---@param count number
---@return string
local function countText(count)
    return count == 1 and L.GUIDE_COUNT_ONE or L.GUIDE_COUNT:format(count)
end

--- Title of the library or the settings.
---@param title string
---@param note string
function Window:SetPage(title, note)
    self.pageTitle:SetText(title)
    self.pageNote:SetText(note)
end

--- The settings with the list of their pages.
---@param page GFSettingPage|nil  the last one without
function Window:ShowSettings(page)
    self.mode = "settings"
    page = page or self.settings.current
    ---@type GFListRow[]
    local rows = {}
    local area
    for _, definition in ipairs(Settings.PAGES) do
        if definition.area ~= area then
            area = definition.area
            rows[#rows + 1] = { text = L["AREA_" .. area], isSection = true }
        end
        rows[#rows + 1] = {
            text = L["PAGE_" .. definition.key], icon = PAGE_ICONS[definition.key],
            iconColor = definition == page and Theme.colors.accent or Theme.colors.muted,
            isSelected = definition == page, isHeader = definition == page, onClick = function() self:ShowSettings(definition) end,
        }
    end
    self.side:SetRows(rows, "settings")
    self:SetPage(L["PAGE_" .. page.key], L.SETTINGS_NOTE)
    self:RefreshControls()
    self.settings:Show(page)
end

function Window:ToggleSettings()
    if self.panel.route then
        return
    end
    if self.mode == "settings" and not GuideFusionDB.isCompact then
        self.mode = self.beforeSettings or "guides"
        self:ShowList()
        return
    end
    self:SetCompact(false)
    self.beforeSettings = self.mode
    self:ShowSettings()
end

--- Asks once more, then deletes an own route.
---@param route GFRoute
---@return GFMenuRow[]
function Window:DeleteRows(route)
    ---@type GFMenuRow[]
    local rows = { { text = L.ROUTE_DELETE_SURE, color = Theme.colors.bright } }
    if Adapter.Progress() == route.id then
        rows[2] = { text = L.DELETE_ACTIVE }
    end
    rows[#rows + 1] = {
        text = L.GUIDE_DELETE, icon = "trash", color = Theme.kinds.complete,
        onClick = function()
            Routes.Delete(route)
            local edited = self.frame and self.panel.route
            -- Another route in the editor may have changes that are not saved.
            if self.frame and (not edited or edited.id == route.id) then
                self:LeaveRoute("guides")
            end
        end,
    }
    return rows
end

---@param route GFRoute
---@param ref GFGuideRef
function Window:ShowRouteMenu(route, ref)
    self.menu:Show({
        { text = L.ADAPT, onClick = function()
            self.ref = ref
            self:EditRoute(Routes.Copy(route))
        end },
        { text = L.GUIDE_DELETE, icon = "trash", submenu = function() return self:DeleteRows(route) end },
    })
end

--- Row for one guide: levels in a box, then the name.
---@param ref GFGuideRef
---@param mode string  view the click leads to
---@return GFListRow
function Window:GuideRow(ref, mode)
    local active = Sources.GetActive()
    local info = DungeonIndex.Get(ref)
    local visitsDungeon = info ~= nil and #info.visited > 0
    local isActive = active ~= nil and active.id == ref.id
    local notes = { ref.group }
    if isActive then
        notes[2] = L.RUNNING_HINT
    end
    if visitsDungeon then
        notes[#notes + 1] = L.DUNGEON .. ": " .. table.concat(info.visited, ", ")
    end
    if info and #info.optional > 0 then
        notes[#notes + 1] = L.OPTIONAL_DUNGEONS:format(table.concat(info.optional, ", "))
    end
    local isCompleted = Progress.IsCompleted(ref)
    local done, total = Progress.CountOf(ref)
    if isCompleted then
        table.insert(notes, 2, L.COMPLETED)
    end
    if done and done > 0 then
        notes[#notes + 1] = L.QUESTS_DONE_LONG:format(done, total)
    end
    local isShown = self.ref ~= nil and self.ref.id == ref.id
    local name, range, fit = Theme.GuideName(ref.name, ref)
    if info and info.low or not range then
        notes[#notes + 1] = range and L.LEVELS_MEASURED or L.LEVELS_UNKNOWN
    end
    return {
        text = ref.name, label = name, badge = range or Theme.NO_LEVELS, badgeColor = fit, note = table.concat(notes, "\n"),
        tail = isActive and L.RUNNING_SHORT or nil, isRunning = isActive,
        -- What is done steps back, the tick says why.
        tailIcon = isCompleted and "done" or not isActive and visitsDungeon and "dungeon" or nil,
        tailColor = isCompleted and Theme.colors.done or Theme.colors.muted,
        color = isCompleted and not isShown and Theme.colors.muted or nil,
        isSelected = isShown,
        action = Favorites.Has(ref) and {
            icon = "star-on", color = Theme.colors.accent, hint = L.FAVORITE_REMOVE, onClick = function() self:ToggleFavorite(ref) end,
        } or nil,
        -- A second click leads on to the map.
        onClick = function()
            if isShown and self.journey then
                self:ShowMap()
            else
                self:Open(ref, mode)
            end
        end,
    }
end

--- Marks a guide or takes the mark away.
---@param ref GFGuideRef
function Window:ToggleFavorite(ref)
    Favorites.Toggle(ref)
    if self.area == "library" then
        self:ShowList()
    else
        self:RefreshControls()
    end
end

--- The guides of the library in groups. What the player has saved is a category of its own.
---@param refs GFGuideRef[]
---@return table<string, { group: GFGuideGroup, route: GFRoute|nil }[]>  by category
---@return table<string, number> counts
local function sortGroups(refs)
    ---@type table<string, { group: GFGuideGroup, route: GFRoute|nil }[]>
    local sorted = { all = {}, own = {}, yes = {}, no = {} }
    ---@type table<string, number>
    local counts = { all = 0, own = 0, yes = 0, no = 0 }

    ---@param category string
    ---@param entry { group: GFGuideGroup, route: GFRoute|nil }
    local function add(category, entry)
        table.insert(sorted[category], entry)
        counts[category] = counts[category] + #entry.group.refs
    end
    for _, group in ipairs(DungeonIndex.Groups(refs)) do
        local route = Routes.Of(group.refs[1])
        if route then
            add("own", { group = group, route = route })
        end
    end
    for _, group in ipairs(Origins.Offered()) do
        add("all", { group = group })
        add(group.hasDungeons and "yes" or "no", { group = group })
    end
    return sorted, counts
end

--- Guides with levels between those of the filter. Reaching into them is enough.
---@param refs GFGuideRef[]
---@return GFGuideRef[] matching
---@return number unknown  left out because nobody knows their levels
function Window:FilterLevels(refs)
    local from, to = self.levelFrom, self.levelTo
    if not (from or to) then
        return refs, 0
    end
    from, to = from or 1, to or math.huge
    if from > to then
        from, to = to, from
    end
    ---@type GFGuideRef[]
    local matching, unknown = {}, 0
    for _, ref in ipairs(refs) do
        local _, low, high = Theme.GuideLevels(ref.name, ref)
        if not (low and high) then
            unknown = unknown + 1
        elseif low <= to and high >= from then
            matching[#matching + 1] = ref
        end
    end
    return matching, unknown
end

--- Second column of the library: what kind of guides there are.
---@param counts table<string, number>
---@param isScanning boolean  dungeons are not known yet
function Window:ShowCategories(counts, isScanning)
    ---@type GFListRow[]
    local rows = {}
    for _, category in ipairs(CATEGORIES) do
        local key = category.key
        local isSelected = self.query == "" and key == self.category
        local isUnknown = isScanning and (key == "yes" or key == "no")
        if key == "all" then -- above: made for the player, below: all there is
            rows[#rows + 1] = { text = "", isDivider = true }
        end
        if key ~= "own" or counts.own > 0 then
            rows[#rows + 1] = {
                text = category.text, icon = category.icon, isSelected = isSelected,
                iconColor = isSelected and Theme.colors.accent or Theme.colors.text,
                tail = isUnknown and "..." or counts[key] and tostring(counts[key]) or nil,
                onClick = function() self:ShowCategory(key) end,
            }
        end
    end
    self.side:SetRows(rows, "library")
end

---@param key string
function Window:ShowCategory(key)
    self.search.box:SetText("")
    self.search.box:ClearFocus()
    self.query = ""
    self.category = key
    self:ShowGuides()
    self.list:ScrollTo(0)
end

--- Guides below the titles of their addons.
---@param rows GFListRow[]
---@param sections GFOriginRefs[]
---@param limit number  of guides for each
---@param hasTitles boolean  without there is only one addon
---@param rowOf fun(ref: GFGuideRef): GFListRow
function Window:AddSections(rows, sections, limit, hasTitles, rowOf)
    for number, section in ipairs(sections) do
        local count = math.min(#section.refs, limit)
        if hasTitles then
            if number > 1 then
                rows[#rows + 1] = { text = "", isGap = true }
            end
            rows[#rows + 1] = { text = section.origin.title, isSource = true, tail = tostring(count) }
        end
        for i = 1, count do
            local row = rowOf(section.refs[i])
            row.indent = hasTitles and GROUP_INDENT or nil
            rows[#rows + 1] = row
        end
    end
end

--- The running guide, then those that suit the character's level and are not finished.
---@param rows GFListRow[]
---@param refs GFGuideRef[]
function Window:AddRecommended(rows, refs)
    local active, level = Sources.GetActive(), UnitLevel("player")
    if active then
        rows[1] = { text = L.CURRENT_GUIDE, isSection = true }
        rows[2] = self:GuideRow(active, "guides")
    end
    rows[#rows + 1] = { text = L.FOR_LEVEL:format(level), isSection = true }
    local unread = Advisor.Unread(refs, level)
    if #unread > 0 then
        self:CountQuests(unread)
    end
    if Progress.HasUnknown(unread) then
        rows[#rows + 1] = { text = self.isInCombat and L.SCAN_COMBAT or L.CHECKING_QUESTS, isHint = true }
        return
    end
    local found, finished = Advisor.Recommend(refs, level, self.wish)
    ---@type GFGuideRef[], table<GFGuideRef, GFAdvice>
    local fitting, adviceOf = {}, {}
    for i, advice in ipairs(found) do
        fitting[i], adviceOf[advice.ref] = advice.ref, advice
    end
    local hasTitles = #Origins.Split(refs) > 1
    self:AddSections(rows, Origins.Split(fitting), hasTitles and MAX_OF_SOURCE or MAX_RECOMMENDED, hasTitles, function(ref)
        local advice, row = adviceOf[ref], self:GuideRow(ref, "guides")
        if advice.done and advice.done > 0 then
            row.tail = row.tail or L.DONE_SHARE:format(advice.done / advice.total * 100)
        end
        row.note = row.note .. "\n" .. L.REACH:format(Advisor.Reach(ref))
        return row
    end)
    if #found == 0 then
        rows[#rows + 1] = { text = L.FIT_NONE, isHint = true }
    end
    if finished > 0 then
        rows[#rows + 1] = { text = finished == 1 and L.FINISHED_OUT_ONE or L.FINISHED_OUT:format(finished), isHint = true }
    end
end

-- A light runs along the line below the title while the ticks are still missing. Seconds for one run, and its length.
local RUN_SECONDS, LIGHT = 1.3, 46
local COUNTER_WIDTH, COUNTER_TEXT_SECONDS = 210, 0.2

--- Says below the title that the guides are still being looked through for what is done.
function Window:CreateCounter()
    local counter = CreateFrame("Frame", nil, self.frame)
    counter:SetSize(COUNTER_WIDTH, 16)
    counter:SetPoint("LEFT", self.pageNote, "LEFT")
    counter.text = Theme.Text(counter, "body", Theme.colors.accent)
    counter.text:SetPoint("LEFT")
    counter.bar = Theme.Bar(counter, COUNTER_WIDTH, 2)
    counter.bar:SetPoint("TOPLEFT", counter, "BOTTOMLEFT", 0, -3)
    counter.light = Theme.Texture(counter.bar, "OVERLAY", nil, Theme.colors.bright)
    counter.light:SetHeight(2)
    local age, sinceText = 0, COUNTER_TEXT_SECONDS
    counter:SetScript("OnShow", function() sinceText = COUNTER_TEXT_SECONDS end)
    counter:SetScript("OnUpdate", function(_, elapsed)
        age, sinceText = (age + elapsed) % RUN_SECONDS, sinceText + elapsed
        if sinceText >= COUNTER_TEXT_SECONDS then
            sinceText = 0
            local share = Progress.Share() or 0
            counter.text:SetText(InCombatLockdown() and L.SCAN_COMBAT or L.COUNTING:format(math.floor(share * 100)))
            counter.bar.fill:SetWidth(math.max(1, COUNTER_WIDTH * share))
        end
        counter.light:SetShown(Settings.Get("motion") and not InCombatLockdown())
        -- It comes in at the left edge and leaves at the right one.
        local from = (COUNTER_WIDTH + LIGHT) * age / RUN_SECONDS - LIGHT
        local left, right = math.max(0, from), math.min(COUNTER_WIDTH, from + LIGHT)
        counter.light:SetPoint("LEFT", left, 0)
        counter.light:SetWidth(math.max(1, right - left))
        counter.light:SetAlpha(0.75)
    end)
    counter:Hide()
    self.counter = counter
end

--- Numbers from last time are brought up to date without a word.
function Window:RefreshCounter()
    local isShown = self.isCounting == true and self.isFirstCount == true and self.mode == "guides" and self.area == "library" and self.category ~= "ideal"
    self.counter:SetShown(isShown)
    self.pageNote:SetShown(self.pageTitle:IsShown() and not isShown) -- it stands in the same place
end

--- Reads what the character has done of these guides, then shows the recommendations.
---@param refs GFGuideRef[]
function Window:CountQuests(refs)
    if self.isCounting then
        return
    end
    self.isCounting, self.isFirstCount = true, Progress.HasUnknown(refs)
    self:RefreshCounter()
    Progress.Read(refs, function()
        self.isCounting = false
        self:RefreshCounter()
        if self.mode == "guides" and self.category == "recommended" and self.query == "" then
            self:ShowGuides()
        end
    end)
end

--- Finds out which guides are done already, then shows the list with their ticks.
---@param refs GFGuideRef[]
function Window:FindCompleted(refs)
    local uncounted = not self.isCounting and Progress.Uncounted(refs) or {}
    if #uncounted == 0 then
        return
    end
    self.isCounting, self.isFirstCount = true, Progress.HasUnknown(uncounted)
    self:RefreshCounter()
    Progress.Read(uncounted, function()
        self.isCounting = false
        self:RefreshCounter()
        if self.mode == "guides" and self.frame:IsShown() and not self.isCreating and not self.panel.route then
            self:ShowGuides()
        end
    end)
end

--- Guides whose name or series holds every word of the search.
---@param rows GFListRow[]
---@param refs GFGuideRef[]
---@return number count
function Window:AddMatches(rows, refs)
    local count = 0
    for _, ref in ipairs(refs) do
        local text, isMatch = (ref.name .. " " .. ref.group):lower(), true
        for word in self.query:lower():gmatch("%S+") do
            isMatch = isMatch and text:find(word, 1, true) ~= nil
        end
        if isMatch then
            count = count + 1
            rows[#rows + 1] = self:GuideRow(ref, "guides")
        end
    end
    if count == 0 then
        rows[1] = { text = L.SEARCH_NONE, isHint = true }
    end
    return count
end

---@param rows GFListRow[]
---@param group GFGuideGroup
---@param route GFRoute|nil  if it is one of the player's own
---@param refs GFGuideRef[]  those of the group that are listed
---@param origin GFGuideOrigin|nil  if the group stands below the title of its addon
function Window:AddGroupRows(rows, group, route, refs, origin)
    local active = Sources.GetActive()
    -- What a filter found lies open, closing a group then only counts for the filter.
    local isFiltered = self.levelFrom ~= nil or self.levelTo ~= nil
    local isOpen = isFiltered and not self.folded[group.name] or not isFiltered and self.expanded[group.name]
    local onRightClick = route and function() self:ShowRouteMenu(route, group.refs[1]) end or nil
    local label = not route and Origins.SeriesName(group.name, origin) or nil
    local indent = origin and GROUP_INDENT or nil
    local isCompleted = Origins.IsCompleted(group)
    rows[#rows + 1] = {
        text = route and Theme.RouteName(route.name) or group.name, label = label, indent = indent,
        isGroup = true, isOpen = isOpen == true, tail = tostring(#refs),
        tailIcon = isCompleted and "done" or nil,
        color = active and Origins.Holds(group, active) and Theme.colors.accent or isCompleted and Theme.colors.muted or nil,
        onRightClick = onRightClick,
        action = route and {
            icon = "trash", hint = L.GUIDE_DELETE, onClick = function() self.menu:Show(self:DeleteRows(route)) end,
        } or nil,
        onClick = function()
            local states = isFiltered and self.folded or self.expanded
            states[group.name] = not states[group.name] or nil
            self:ShowGuides()
        end,
    }
    if not isOpen then
        return
    end
    for _, ref in ipairs(refs) do
        local row = self:GuideRow(ref, "guides")
        row.onRightClick, row.indent = onRightClick, indent
        rows[#rows + 1] = row
    end
end

--- The groups of a category. As soon as guides come from several addons, each addon has a title
--- above its groups.
---@param rows GFListRow[]
---@param entries { group: GFGuideGroup, route: GFRoute|nil }[]
---@param hasTitles boolean
---@return number count
---@return number unknown  left out by the filter because nobody knows their levels
function Window:AddCategory(rows, entries, hasTitles)
    local count, unknown, active = 0, 0, Sources.GetActive()
    local activeKey = active and Origins.Of(active).key
    for _, section in ipairs(Origins.Sort(entries)) do
        local origin, listed = section.origin, 0
        local isClosed = hasTitles and self.closedSources[origin.key] == true
        ---@type GFListRow
        local title = {
            text = origin.title, isSource = true, tail = "", isOpen = not isClosed,
            -- While it is closed, it stands for the running guide in it.
            color = isClosed and origin.key == activeKey and Theme.colors.accent or nil,
            onClick = function()
                self.closedSources[origin.key] = not isClosed or nil
                self:ShowGuides()
            end,
        }
        for _, entry in ipairs(section.entries) do
            local matching, skipped = self:FilterLevels(entry.group.refs)
            unknown = unknown + skipped
            if #matching > 0 then
                if hasTitles and listed == 0 then
                    if #rows > 0 and not rows[#rows].isSource then
                        rows[#rows + 1] = { text = "", isGap = true }
                    end
                    rows[#rows + 1] = title
                end
                listed = listed + #matching
                if not isClosed then
                    self:AddGroupRows(rows, entry.group, entry.route, matching, hasTitles and origin or nil)
                end
            end
        end
        title.tail = tostring(listed)
        count = count + listed
    end
    return count, unknown
end

--- The marked guides, below the titles of their addons if there are several.
---@param rows GFListRow[]
---@param refs GFGuideRef[]
---@param hasTitles boolean
---@return number count
---@return number unknown  left out by the filter because nobody knows their levels
function Window:AddFavorites(rows, refs, hasTitles)
    local matching, unknown = self:FilterLevels(refs)
    self:AddSections(rows, Origins.Split(matching), #matching, hasTitles, function(ref) return self:GuideRow(ref, "guides") end)
    return #matching, unknown
end

--- The guides of a category or of a search.
function Window:ShowGuides()
    self.mode = "guides"
    local refs = Sources.GetGuides()
    local pending = DungeonIndex.Pending(refs)
    local sorted, counts = sortGroups(refs)
    local favorites = Favorites.Among(refs)
    counts.favorites = #favorites
    if self.category == "own" and counts.own == 0 then
        self.category = "all" -- the last one was deleted
    end
    ---@type GFListRow[]
    local rows = {}
    local title, count, total, unknown = L.SEARCH, 0, 0, 0
    -- Another area may still be on the screen, so IsIdealPage does not know yet.
    local isIdeal = self.category == "ideal" and self.query == ""
    if isIdeal then
        title, rows = L.IDEAL_TITLE, self:IdealRows()
    elseif #refs == 0 then
        title = L.GUIDES
        rows[1] = { text = Sources.EmptyHint(), isHint = true }
    elseif self.query ~= "" then
        local matching
        matching, unknown = self:FilterLevels(refs)
        count = self:AddMatches(rows, matching)
    elseif self.category == "recommended" then
        title, count = L.RECOMMENDED_GUIDES, #refs
        self:AddRecommended(rows, refs)
    elseif self.category == "favorites" then
        title, total = L.FAVORITES, #favorites
        count, unknown = self:AddFavorites(rows, favorites, #Origins.Sort(sorted.all) > 1)
        if count == 0 then
            rows[1] = { text = total > 0 and L.FILTER_NONE or L.FAVORITES_EMPTY, isHint = true }
        end
    else
        for _, category in ipairs(CATEGORIES) do
            title = category.key == self.category and category.text or title
        end
        total = counts[self.category]
        -- The player's own list stays plain, there everything is a route.
        local hasTitles = self.category ~= "own" and #Origins.Sort(sorted.all) > 1
        count, unknown = self:AddCategory(rows, sorted[self.category], hasTitles)
        if count == 0 then
            rows[1] = { text = total > 0 and L.FILTER_NONE or L.CATEGORY_EMPTY, isHint = true }
        end
    end
    if unknown > 0 then
        rows[#rows + 1] = { text = unknown == 1 and L.FILTER_UNKNOWN_ONE or L.FILTER_UNKNOWN:format(unknown), isHint = true }
    end
    self:ShowCategories(counts, #pending > 0)
    local isRecommended = self.query == "" and self.category == "recommended" and #refs > 0
    self:SetPage(title, (isRecommended and L.LEVEL:format(UnitLevel("player")) .. "  ·  " or "")
        .. (isIdeal and L.IDEAL_FROM:format(UnitLevel("player"), self:IdealTarget())
            or count < total and L.COUNT_OF:format(count, countText(total)) or countText(count)))
    self:RefreshControls()
    self:RefreshCounter()
    self.list:SetRows(rows, self.query ~= "" and "matches" or "guides:" .. self.category)
    if #pending > 0 then
        self:ScanDungeons(refs, pending)
    elseif not isIdeal then
        self:FindCompleted(refs)
    end
end

--- Shows the first of the guides unless one of them is shown already.
---@param refs GFGuideRef[]
---@param mode string
function Window:OpenFirst(refs, mode)
    if not refs[1] then
        return
    end
    for _, ref in ipairs(refs) do
        if self.ref and self.ref.id == ref.id then
            return
        end
    end
    self:Open(refs[1], mode)
end

--- All dungeons, and the guides that lead to the picked one.
function Window:ShowDungeons()
    self.mode = "dungeons"
    local refs = Sources.GetGuides()
    local pending = DungeonIndex.Pending(refs)
    local entries = DungeonIndex.Dungeons(refs)
    ---@type GFDungeonEntry|nil
    local shown
    for _, entry in ipairs(entries) do
        if entry.name == self.dungeon or not shown and #entry.visitedBy > 0 then
            shown = entry
        end
    end
    shown = shown or entries[1]
    ---@type GFListRow[]
    local names = {}
    for _, entry in ipairs(entries) do
        local isSelected = entry == shown
        names[#names + 1] = {
            text = entry.name, icon = "dungeon", isSelected = isSelected,
            iconColor = isSelected and Theme.colors.accent or #entry.visitedBy > 0 and Theme.kinds.dungeon or Theme.colors.muted,
            tail = tostring(#entry.visitedBy),
            onClick = function()
                self.dungeon = entry.name
                self:ShowDungeons()
                self:OpenFirst(#entry.visitedBy > 0 and entry.visitedBy or entry.optionalIn, "dungeons")
            end,
        }
    end
    self.side:SetRows(names, "dungeons")

    ---@type GFListRow[]
    local rows = {}
    ---@param title string
    ---@param guides GFGuideRef[]
    local function addGuides(title, guides)
        if #guides == 0 then
            return
        end
        rows[#rows + 1] = { text = title, isSection = true }
        for _, ref in ipairs(guides) do
            rows[#rows + 1] = self:GuideRow(ref, "dungeons")
        end
    end
    if shown then
        addGuides(L.VISITED_BY, shown.visitedBy)
        addGuides(L.OPTIONAL_IN, shown.optionalIn)
        self:SetPage(shown.name, countText(#shown.visitedBy + #shown.optionalIn))
    else
        rows[1] = { text = L.NO_DUNGEONS, isHint = true }
        self:SetPage(L.DUNGEONS, "")
    end
    self:RefreshControls()
    self.list:SetRows(rows, "dungeons:" .. (shown and shown.name or ""))
    if #pending > 0 then
        self:ScanDungeons(refs, pending)
    end
end

--- Refreshes the lists in its current mode.
function Window:ShowList()
    if self.mode == "guides" then
        self:ShowGuides()
    elseif self.mode == "dungeons" then
        self:ShowDungeons()
    elseif self.mode == "items" then
        self:ShowItems()
    elseif self.mode == "route" then
        self:ShowRoute()
    elseif self.mode == "settings" then
        self:ShowSettings()
    elseif self.mode == "news" then
        self:ShowNews()
    else
        self:ShowStations()
    end
end

--- The running guide with its progress, always in sight below the categories.
---@param parent Frame|table
---@param width number
---@return Button|table
function Window:CreateCurrent(parent, width)
    local current = CreateFrame("Button", nil, parent)
    current:SetSize(width, CURRENT_HEIGHT)
    current:SetPoint("BOTTOMLEFT")
    local rule = Theme.Rule(current)
    rule:SetPoint("TOPLEFT", PADDING, 0)
    rule:SetPoint("TOPRIGHT", -PADDING, 0)
    local wash = Theme.Texture(current, "BACKGROUND", Theme.Media("fade"), Theme.colors.hover)
    wash:SetPoint("TOPLEFT", 1, -1)
    wash:SetPoint("BOTTOMRIGHT", 0, 1)
    wash:Hide()
    local caption = Theme.Text(current, "small", Theme.colors.muted)
    caption:SetPoint("TOPLEFT", PADDING, -13)
    caption:SetText(L.CURRENT_GUIDE)
    current.count = Theme.Text(current, "small", Theme.colors.muted)
    current.count:SetPoint("TOPRIGHT", -PADDING, -13)
    current.name = Theme.Text(current, "body", Theme.colors.bright)
    current.badge = Theme.Badge(current)
    current.badge:SetPoint("TOPLEFT", PADDING, -31)
    current.bar = Theme.Bar(current, width - PADDING * 2, BAR_HEIGHT)
    current.bar:SetPoint("BOTTOMLEFT", PADDING, 18)
    current:SetScript("OnClick", function()
        self:GoToActive()
        self:ShowMap()
    end)
    current:SetScript("OnEnter", function()
        ns.Motion.Light(wash, true)
        ns.Tip:SetOwner(current, "ANCHOR_TOP")
        ns.Tip:SetText(L.NOW)
        ns.Tip:Show()
    end)
    current:SetScript("OnLeave", function()
        ns.Motion.Light(wash, false)
        ns.Tip:Hide()
    end)
    current:Hide()
    return current
end

function Window:RefreshCurrent()
    local active = Sources.GetActive()
    local source = active and Sources.Get(active.sourceId)
    local state = source and source.GetState(0)
    local current = self.current
    local isShown = state ~= nil and self.area == "library"
    if active and state and isShown then
        Theme.SetGuide(current.name, current.badge, active.name, current:GetWidth() - PADDING * 2, active)
        current.count:SetText(("%d/%d"):format(state.step, state.total))
        current.bar:SetShare(math.min(1, state.step / math.max(1, state.total)))
    end
    current:SetShown(isShown)
end

--- Line above it, while guides are being read.
---@param parent Frame|table
---@param width number
---@return Frame|table
function Window:CreateProgress(parent, width)
    local progress = CreateFrame("Frame", nil, parent)
    progress:SetSize(width, PROGRESS_HEIGHT)
    progress:SetPoint("BOTTOMLEFT", 0, CURRENT_HEIGHT + 4)
    progress.text = Theme.Text(progress, "small", Theme.colors.muted)
    progress.text:SetPoint("TOPLEFT", PADDING, -4)
    progress.text:SetPoint("RIGHT", -PADDING, 0)
    progress.bar = Theme.Bar(progress, width - PADDING * 2, BAR_HEIGHT)
    progress.bar:SetPoint("BOTTOMLEFT", PADDING, 8)
    progress:Hide()
    return progress
end

--- Shows how far the search for dungeons is. The guide list stays usable meanwhile, the
--- views that need the result wait for it.
function Window:RefreshScan()
    self:RefreshCurrent()
    if self.isCreating then
        return -- the loader belongs to the new route
    end
    local scan, isLibrary = self.scan, self.area == "library"
    local isWaiting = isLibrary and self.mode ~= "guides"
    self.progress:SetShown(scan ~= nil and isLibrary and not isWaiting)
    local head = self.panel:PlaceHead()
    self.list:SetInset(self.area == "route" and head or 0)
    if scan then
        self.progress.text:SetText(self.isInCombat and L.SCAN_COMBAT or L.SCAN_PROGRESS:format(scan.done, scan.total))
        self.progress.bar:SetShare(scan.done / math.max(1, scan.total))
    end
    if scan and isWaiting then
        self.loader:Show(L.CHECKING, self.isInCombat and L.SCAN_COMBAT or scan.name, scan.done, scan.total)
    elseif scan or not isWaiting then
        self.loader:Hide()
    end
end

--- Sorts the guides by dungeons in the background.
---@param refs GFGuideRef[]
---@param pending GFGuideRef[]
function Window:ScanDungeons(refs, pending)
    if self.scan then
        return
    end
    self.scan = { done = 0, total = #pending, name = pending[1].name }
    self:RefreshScan()
    DungeonIndex.Scan(refs, function(done, total, following)
        self.scan = following and { done = done, total = total, name = following.name } or nil
        if following then
            self:RefreshScan()
        elseif not self.isCreating and (self.mode == "guides" or self.mode == "dungeons") then
            self:ShowList()
            self.loader:Finish()
        end
    end)
end

--- The list: stations of the opened journey, the current one with its steps.
function Window:ShowStations()
    self.mode = "stations"
    self:RefreshControls()
    local journey = self.journey
    if not journey then
        return
    end
    ---@type GFListRow[]
    local rows = {}
    ---@type table<number, number>  node index -> row
    self.goalRows = {}
    local lastChapter
    for i, station in ipairs(journey.stations) do
        if station.chapter ~= lastChapter then
            lastChapter = station.chapter
            local chapter = journey.chapters[station.chapter]
            if #journey.chapters > 1 then -- a single one stands above the list
                rows[#rows + 1] = { text = chapter.name, label = Theme.GuideTitle(chapter.name), isSection = true }
            end
            if #chapter.skippedDungeons > 0 then
                rows[#rows + 1] = {
                    text = L.SKIPPED_DUNGEONS:format(table.concat(chapter.skippedDungeons, ", ")),
                    isHint = true,
                }
            end
        end
        local isDungeon = station.kind == "dungeon"
        local isDone = self.stationIndex ~= nil and i < self.stationIndex
        rows[#rows + 1] = {
            text = station.title,
            icon = isDungeon and "dungeon" or isDone and "done" or "waypoint",
            iconColor = isDone and Theme.colors.done or isDungeon and Theme.kinds.dungeon or nil,
            isHeader = i == self.stationIndex,
            onClick = function() self:Visit(station.first) end,
        }
        if i == self.stationIndex then
            self.stationRow = #rows
            self:AddGoalRows(rows, station)
        end
    end
    self.list:SetRows(rows, "stations")
end

--- One line for a step, without inline icons.
---@param node GFNode
---@return string
local function shortText(node)
    for _, text in ipairs({ node.title or "", node.text or "" }) do
        for line in text:gsub("|T.-|t", ""):gmatch("[^\n]+") do
            line = strtrim(line)
            if line ~= "" then
                return ns.Names.Translate(line)
            end
        end
    end
    return Theme.SignText(node)
end

---@param rows GFListRow[]
---@param station GFStation
function Window:AddGoalRows(rows, station)
    for _, index in ipairs(Journey.Goals(self.journey, station)) do
        local node = self.journey.nodes[index]
        local _, color = Theme.Sign(node)
        rows[#rows + 1] = {
            text = shortText(node),
            note = Theme.SignText(node) .. (node.text and "\n" .. ns.Names.Translate(node.text) or ""),
            icon = Theme.SignName(node), iconColor = color, indent = STEP_INDENT,
            isSelected = index == self.goal,
            onClick = function() self:Visit(index) end,
        }
        self.goalRows[index] = #rows
    end
end
