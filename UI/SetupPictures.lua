local _, ns = ...

local L, Theme = ns.L, ns.Theme

-- Small copies of the step and the group window for the setup, one for each view. They are drawn like the
-- windows themselves but do nothing, and show the same example in every view, so the difference is seen.
---@class GFSetupPictures
local Pictures = {}
ns.SetupPictures = Pictures

local TITLE, TOOLS, FOOT = 26, 22, 18
local EDGE, GAP, ICON, GLYPH = 9, 5, 11, 11
local BADGE, SMALL_BADGE, BADGE_EDGE = 25, 19, 2
local TAB_WIDTH, TAB_HEIGHT = 26, 17
local ROW, SMALL_ROW = 17, 15
local SHARE = 0.37

---@class GFPicture
---@field frame Frame|table
---@field width number
---@field top number  where the next line begins
local Picture = {}
Picture.__index = Picture

---@param parent Frame|table
---@param width number
---@return GFPicture
local function newPicture(parent, width)
    local frame = CreateFrame("Frame", nil, parent, "BackdropTemplate")
    Theme.Panel(frame, Theme.colors.background)
    Theme.Border(frame)
    frame:SetWidth(width)
    return setmetatable({ frame = frame, width = width, top = 0 }, Picture)
end

---@param text string
---@param role GFTextRole
---@param color GFColor
---@param left number
---@param middle number  from the upper edge
---@param room number|nil  free at the right
---@return FontString|table
function Picture:Text(text, role, color, left, middle, room)
    local line = Theme.Text(self.frame, role, color)
    line:SetWordWrap(false)
    line:SetPoint("LEFT", self.frame, "TOPLEFT", left, -middle)
    line:SetWidth(self.width - left - (room or EDGE))
    line:SetText(text)
    return line
end

---@param text string
---@param color GFColor
---@param middle number
---@param right number|nil
---@return FontString|table
function Picture:Side(text, color, middle, right)
    local line = Theme.Text(self.frame, "small", color)
    line:SetPoint("RIGHT", self.frame, "TOPRIGHT", -(right or EDGE), -middle)
    line:SetText(text)
    return line
end

---@param icon string
---@param color GFColor
---@param left number  of its middle, from the right edge if negative
---@param middle number
---@param size number|nil
function Picture:Icon(icon, color, left, middle, size)
    local texture = Theme.Texture(self.frame, "ARTWORK", Theme.Media(icon), color)
    texture:SetSize(size or ICON, size or ICON)
    texture:SetPoint("CENTER", self.frame, left < 0 and "TOPRIGHT" or "TOPLEFT", left, -middle)
end

function Picture:Rule()
    local rule = Theme.Rule(self.frame)
    rule:SetPoint("TOPLEFT", 1, -self.top)
    rule:SetSize(self.width - 2, 1)
    self.top = self.top + 1
end

--- Title with the buttons at its right.
---@param text string
---@param icons string[]  from the right
---@param note string|nil
function Picture:Title(text, icons, note)
    local facets = Theme.Facets(self.frame, TITLE + 16, 0.35)
    facets:SetPoint("TOPLEFT", 1, -1)
    facets:SetPoint("TOPRIGHT", -1, -1)
    local title = Theme.Text(self.frame, "note", Theme.colors.bright)
    title:SetPoint("LEFT", self.frame, "TOPLEFT", EDGE, -TITLE / 2)
    title:SetText(text)
    if note then
        local beside = Theme.Text(self.frame, "small", Theme.colors.muted)
        beside:SetPoint("LEFT", title, "RIGHT", GAP + 2, 0)
        beside:SetText(note)
    end
    for i, icon in ipairs(icons) do
        self:Icon(icon, Theme.colors.text, -EDGE - GLYPH / 2 - (i - 1) * (GLYPH + 7), TITLE / 2, GLYPH)
    end
    self.top = TITLE
end

--- A line with a sign.
---@param icon string
---@param iconColor GFColor
---@param text string
---@param color GFColor
---@param height number|nil
---@param box string|nil
function Picture:Line(icon, iconColor, text, color, height, box)
    height = height or ROW
    local middle = self.top + height / 2
    self:Icon(icon, iconColor, EDGE + ICON / 2, middle)
    self:Text(text, "small", color, EDGE + ICON + 6, middle, EDGE + (box and ICON + 4 or 0))
    if box then
        self:Icon(box, box == "box-on" and Theme.colors.done or Theme.colors.muted, -EDGE - ICON / 2, middle)
    end
    self.top = self.top + height
end

--- The menu of the smallest views: a tab on top of the window.
function Picture:Tab()
    local tab = CreateFrame("Frame", nil, self.frame, "BackdropTemplate")
    Theme.Panel(tab, Theme.colors.background)
    tab:SetSize(TAB_WIDTH, TAB_HEIGHT)
    tab:SetPoint("BOTTOMRIGHT", self.frame, "TOPRIGHT", -EDGE - 2, -1)
    local icon = Theme.Texture(tab, "ARTWORK", Theme.Media("more"), Theme.colors.muted)
    icon:SetSize(GLYPH, GLYPH)
    icon:SetPoint("CENTER")
end

---@return Frame|table
function Picture:Finish()
    self.frame:SetHeight(self.top)
    return self.frame
end

--- How the step window looks in one of its views.
---@param parent Frame|table
---@param width number
---@param view "full"|"compact"|"ultra"
---@return Frame|table
function Pictures.Steps(parent, width, view)
    local picture, colors, kinds = newPicture(parent, width), Theme.colors, Theme.kinds
    if view == "ultra" then
        picture:Tab()
        picture.top = GAP
        picture:Line("objective", kinds.complete, L.SAMPLE_TASK, colors.bright)
        picture:Text(L.SAMPLE_COUNT .. "  ·  37 %", "small", colors.muted, EDGE + ICON + 6, picture.top + SMALL_ROW / 2)
        picture.top = picture.top + SMALL_ROW + GAP
        return picture:Finish()
    end
    picture:Title(L.SAMPLE_GUIDE, { "sidebar", "more", "pause" })
    local middle = TITLE + TOOLS / 2
    picture:Icon("back", colors.text, EDGE + 3, middle, 8)
    local count = picture:Text(L.SAMPLE_COUNT, "small", colors.text, EDGE + 13, middle)
    picture:Icon("expand", colors.text, EDGE + 13 + count:GetStringWidth() + 9, middle, 8)
    picture:Icon("pin", colors.text, -EDGE - GLYPH / 2, middle, GLYPH)
    picture:Icon("chart", colors.text, -EDGE - GLYPH / 2 - GLYPH - 7, middle, GLYPH)
    picture.top = TITLE + TOOLS
    picture:Rule()
    picture.top = picture.top + GAP
    picture:Line("talk", colors.done, L.SAMPLE_TALK, colors.muted, nil, "box-on")
    picture:Line("objective", kinds.complete, L.SAMPLE_TASK, colors.bright, nil, "box")
    picture.top = picture.top + GAP
    picture:Rule()
    picture.top = picture.top + GAP
    if view == "compact" then
        picture:Text(L.COMING_UP, "small", colors.muted, EDGE, picture.top + SMALL_ROW / 2)
        picture.top = picture.top + SMALL_ROW
        for i = 3, 4 do
            picture:Line("dot-small", colors.muted, L["SAMPLE_STEP" .. i], colors.text, SMALL_ROW)
        end
    else
        for i = 1, 6 do
            if i == 2 then
                local wash = Theme.Texture(picture.frame, "BORDER", nil, colors.selected)
                wash:SetPoint("TOPLEFT", 1, -picture.top)
                wash:SetSize(width - 2, SMALL_ROW)
            end
            picture:Line(i == 1 and "done" or i == 2 and "play" or "dot-small", i == 1 and colors.done or i == 2 and colors.accent or colors.muted,
                L["SAMPLE_STEP" .. i], i == 2 and colors.bright or i == 1 and colors.muted or colors.text, SMALL_ROW)
        end
    end
    picture.top = picture.top + GAP
    picture:Rule()
    picture:Side("37 %", colors.text, picture.top + FOOT / 2)
    local bar = Theme.Bar(picture.frame, width - EDGE * 2 - 34, 3)
    bar:SetPoint("LEFT", picture.frame, "TOPLEFT", EDGE, -picture.top - FOOT / 2)
    bar.fill:SetWidth(bar:GetWidth() * SHARE)
    picture.top = picture.top + FOOT
    return picture:Finish()
end

---@type { name: string, color: GFColor, level: number, share: number, rested: number, step: string, side: string, ahead: boolean, more: string }[]
local MEMBERS = {
    { name = "SAMPLE_NAME1", color = { 0.25, 0.78, 0.92, 1 }, level = 24, share = 0.7, rested = 0.2, step = "SAMPLE_TASK", side = "PARTY_SAME", more = "SAMPLE_NEAR" },
    { name = "SAMPLE_NAME2", color = { 1, 0.49, 0.04, 1 }, level = 23, share = 0.35, rested = 0, step = "SAMPLE_STEP5", side = "SAMPLE_AHEAD", ahead = true, more = "SAMPLE_FAR" },
}

---@param picture GFPicture
---@param member table
---@param size number
---@param middle number
local function addBadge(picture, member, size, middle)
    local badge = CreateFrame("Frame", nil, picture.frame)
    badge:SetSize(size, size)
    badge:SetPoint("LEFT", picture.frame, "TOPLEFT", EDGE + 4, -middle)
    Theme.Texture(badge, "BACKGROUND", Theme.Media("disc"), Theme.colors.track):SetAllPoints()
    local color = member.color
    local rested, reached = Theme.Sector(badge, size, 1), Theme.Sector(badge, size, 2)
    rested:SetColor({ color[1] * 0.45, color[2] * 0.45, color[3] * 0.45, 1 })
    rested:SetShare(member.share + member.rested)
    reached:SetColor(color)
    reached:SetShare(member.share)
    local face = CreateFrame("Frame", nil, badge)
    face:SetFrameLevel(badge:GetFrameLevel() + 3)
    face:SetAllPoints()
    local ground = Theme.Texture(face, "BORDER", Theme.Media("disc"), Theme.colors.sunken)
    ground:SetPoint("TOPLEFT", BADGE_EDGE, -BADGE_EDGE)
    ground:SetPoint("BOTTOMRIGHT", -BADGE_EDGE, BADGE_EDGE)
    local level = Theme.Text(face, "small", Theme.colors.bright)
    level:SetPoint("CENTER")
    level:SetText(tostring(member.level))
end

--- How the group window looks in one of its views.
---@param parent Frame|table
---@param width number
---@param view "full"|"compact"|"ultra"
---@return Frame|table
function Pictures.Group(parent, width, view)
    local picture, colors = newPicture(parent, width), Theme.colors
    local isUltra, isFull = view == "ultra", view == "full"
    if isUltra then
        picture:Tab()
    else
        picture:Title(L.PARTY_TITLE, { "more", "steps" }, L.SYNC_YOU_LEAD)
        picture:Rule()
    end
    picture.top = picture.top + GAP
    for _, member in ipairs(MEMBERS) do
        local height = isUltra and SMALL_BADGE + GAP or isFull and 68 or 38
        local size, top = isUltra and SMALL_BADGE or BADGE, picture.top
        local left = EDGE + 4 + size + 7
        if not isUltra then
            local card = CreateFrame("Frame", nil, picture.frame)
            card:SetFrameLevel(picture.frame:GetFrameLevel())
            card:SetPoint("TOPLEFT", GAP, -top)
            card:SetSize(width - GAP * 2, height)
            Theme.Card(card, colors.quiet)
        end
        local middle = isUltra and top + height / 2 or top + 12
        local side = picture:Side(L[member.side], member.ahead and colors.accent or colors.done, middle, EDGE + 3)
        picture:Text(L[member.name], "note", member.color, left, middle, EDGE + side:GetStringWidth() + 8)
        addBadge(picture, member, size, isUltra and middle or top + 19)
        if not isUltra then
            picture:Text(L[member.step], "small", colors.text, left, top + 27, EDGE + 4)
        end
        if isFull then
            picture:Text(L[member.more], "small", colors.muted, left, top + 42, EDGE + 4)
            picture:Icon("done", colors.done, left + ICON / 2, top + 56, 9)
            picture:Text(L.SYNC_READY, "small", colors.done, left + ICON + 4, top + 56, EDGE + 4)
        end
        picture.top = top + height + (isUltra and 0 or 4)
    end
    picture.top = picture.top + GAP - (isUltra and 0 or 4)
    return picture:Finish()
end
