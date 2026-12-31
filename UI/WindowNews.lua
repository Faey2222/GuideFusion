local _, ns = ...

local L, Theme = ns.L, ns.Theme
local Window = ns.MainWindow

-- The page "What's new": the versions in the second column, beside them what the picked one brought.

---@class GFNewsSection
---@field key GFNewsKind
---@field color GFColor
---@type GFNewsSection[]
local SECTIONS = {
    { key = "new", color = Theme.colors.accent },
    { key = "changed", color = Theme.modes.fly },
    { key = "fixed", color = Theme.colors.done },
    { key = "note", color = Theme.colors.muted },
}
local HEADING_HEIGHT, DOT, SECTION_GAP, LINE_SPACING = 26, 7, 22, 3
-- What is new stands in tiles, two in a row, everything else in lines with the headline at the left.
local TILE_GAP, TILE_PADDING, SIGN, SIGN_ICON, SIGN_GAP, TEXT_GAP = 10, 14, 34, 18, 12, 4
local LINE_PADDING, LINE_ROOM, HEADLINE_WIDTH = 16, 11, 196
local BAR_ROOM, WHEEL_PIXELS = 20, 60

---@class GFNewsPage
---@field frame Frame|table
---@field width number
---@field height number
---@field offset number
---@field sheets table<string, Frame|table>  by version
---@field sheet Frame|table|nil
local Page = {}
Page.__index = Page

---@param parent Frame|table
---@param width number
---@param height number
---@return GFNewsPage
local function newPage(parent, width, height)
    local self = setmetatable({ width = width, height = height, offset = 0, sheets = {} }, Page)
    local frame = CreateFrame("Frame", nil, parent)
    self.frame = frame
    frame:SetSize(width, height)
    frame:SetClipsChildren(true)
    frame:EnableMouseWheel(true)
    frame:SetScript("OnMouseWheel", function(_, delta) self:ScrollTo(self.offset - delta * WHEEL_PIXELS) end)
    self.bar = ns.ScrollBar.New(frame, function(share) self:ScrollTo(share * (self.sheet.height - height)) end)
    return self
end

---@param parent Frame|table
---@param role GFTextRole
---@param color GFColor
---@param width number
---@param text string
---@return FontString|table
local function addText(parent, role, color, width, text)
    local line = Theme.Text(parent, role, color)
    line:SetWidth(width)
    line:SetWordWrap(true)
    line:SetSpacing(LINE_SPACING)
    line:SetText(text)
    return line
end

--- A tile with a sign, for something new.
---@param parent Frame|table
---@param news GFNews
---@param width number
---@return Frame|table tile
---@return number height
local function newTile(parent, news, width)
    local tile = CreateFrame("Frame", nil, parent)
    Theme.Card(tile, Theme.colors.quiet)
    local sign = CreateFrame("Frame", nil, tile)
    sign:SetSize(SIGN, SIGN)
    sign:SetPoint("TOPLEFT", TILE_PADDING, -TILE_PADDING)
    Theme.Card(sign, Theme.colors.selected)
    local icon = Theme.Texture(sign, "ARTWORK", Theme.Media(news.icon or "plus"), Theme.colors.accent)
    icon:SetSize(SIGN_ICON, SIGN_ICON)
    icon:SetPoint("CENTER")
    local left = TILE_PADDING + SIGN + SIGN_GAP
    local room = width - left - TILE_PADDING
    local title = addText(tile, "heading", Theme.colors.bright, room, news.title)
    title:SetPoint("TOPLEFT", left, -TILE_PADDING)
    local text = addText(tile, "note", Theme.colors.muted, room, news.text)
    local top = TILE_PADDING + title:GetStringHeight() + TEXT_GAP
    text:SetPoint("TOPLEFT", left, -top)
    return tile, math.max(top + text:GetStringHeight(), TILE_PADDING + SIGN) + TILE_PADDING
end

---@param sheet Frame|table
---@param list GFNews[]
---@param width number
---@param top number
---@return number bottom
local function addTiles(sheet, list, width, top)
    local half = (width - TILE_GAP) / 2
    for i = 1, #list, 2 do
        local isAlone = list[i + 1] == nil
        local size = isAlone and width or half
        local first, height = newTile(sheet, list[i], size)
        first:SetPoint("TOPLEFT", 0, -top)
        if not isAlone then
            local second, other = newTile(sheet, list[i + 1], half)
            height = math.max(height, other)
            second:SetPoint("TOPLEFT", half + TILE_GAP, -top)
            second:SetSize(half, height)
        end
        first:SetSize(size, height)
        top = top + height + TILE_GAP
    end
    return top - TILE_GAP
end

---@param sheet Frame|table
---@param list GFNews[]
---@param width number
---@param top number
---@return number bottom
local function addLines(sheet, list, width, top)
    local card = CreateFrame("Frame", nil, sheet)
    Theme.Card(card, Theme.colors.quiet)
    card:SetPoint("TOPLEFT", 0, -top)
    local left, bottom = LINE_PADDING + HEADLINE_WIDTH + LINE_PADDING, 0
    for i, news in ipairs(list) do
        if i > 1 then
            local rule = Theme.Rule(card)
            rule:SetWidth(width - LINE_PADDING * 2)
            rule:SetPoint("TOPLEFT", LINE_PADDING, -bottom)
        end
        local title = addText(card, "body", Theme.colors.bright, HEADLINE_WIDTH, news.title)
        title:SetPoint("TOPLEFT", LINE_PADDING, -bottom - LINE_ROOM)
        local text = addText(card, "note", Theme.colors.muted, width - left - LINE_PADDING, news.text)
        text:SetPoint("TOPLEFT", left, -bottom - LINE_ROOM)
        bottom = bottom + math.max(title:GetStringHeight(), text:GetStringHeight()) + LINE_ROOM * 2
    end
    card:SetSize(width, bottom)
    return top + bottom
end

--- The kinds of news one below the other, the most interesting one first.
---@param release GFRelease
---@return Frame|table
function Page:Build(release)
    local sheet = CreateFrame("Frame", nil, self.frame)
    local width, top = self.width - BAR_ROOM, 0
    for _, section in ipairs(SECTIONS) do
        ---@type GFNews[]
        local list = release[section.key] or {}
        if #list > 0 then
            local dot = Theme.Texture(sheet, "ARTWORK", Theme.Media("disc"), section.color)
            dot:SetSize(DOT, DOT)
            dot:SetPoint("LEFT", sheet, "TOPLEFT", 1, -top - HEADING_HEIGHT / 2 + 3)
            local heading = Theme.Text(sheet, "body", Theme.colors.bright)
            heading:SetPoint("LEFT", dot, "RIGHT", 8, 0)
            heading:SetText(L["NEWS_" .. section.key])
            top = (section.key == "new" and addTiles or addLines)(sheet, list, width, top + HEADING_HEIGHT) + SECTION_GAP
        end
    end
    sheet.height = math.max(1, top - SECTION_GAP)
    sheet:SetSize(width, sheet.height)
    return sheet
end

---@param offset number
function Page:ScrollTo(offset)
    self.offset = math.max(0, math.min(self.sheet.height - self.height, offset))
    self.sheet:SetPoint("TOPLEFT", 0, self.offset)
    self.bar:Place(0, self.height, self.sheet.height, self.offset)
end

---@param release GFRelease
function Page:Show(release)
    self.sheets[release.version] = self.sheets[release.version] or self:Build(release)
    local sheet = self.sheets[release.version]
    for _, other in pairs(self.sheets) do
        other:SetShown(other == sheet)
    end
    self.frame:Show()
    if self.sheet ~= sheet then
        self.sheet = sheet
        self:ScrollTo(0)
    end
end

--- Made on the first visit, hardly anybody reads it every day.
---@param width number
---@param height number
---@param left number
---@param top number
function Window:PlaceNews(width, height, left, top)
    self.newsPlace = { width = width, height = height, left = left, top = top }
end

--- What the versions brought.
---@param release GFRelease|nil  the last one shown without, at first the newest
function Window:ShowNews(release)
    self.mode = "news"
    release = release or self.release or ns.ReleaseNotes[1]
    self.release = release
    if not self.news then
        local place = self.newsPlace
        self.news = newPage(self.frame, place.width, place.height)
        self.news.frame:SetPoint("TOPLEFT", place.left, -place.top)
    end
    ---@type GFListRow[]
    local rows = { { text = L.NEWS_VERSIONS, isSection = true } }
    for i, other in ipairs(ns.ReleaseNotes) do
        rows[#rows + 1] = {
            text = other.version, tail = i == 1 and L.NEWS_LATEST or nil,
            isSelected = other == release, isHeader = other == release, onClick = function() self:ShowNews(other) end,
        }
    end
    self.side:SetRows(rows, "news")
    self:SetPage(L.NEWS_TITLE:format(release.version), L.NEWS_NOTE)
    self:RefreshControls()
    self.news:Show(release)
end
