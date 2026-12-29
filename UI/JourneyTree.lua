local _, ns = ...

local L, Theme, Journey = ns.L, ns.Theme, ns.Journey

-- The journey as a tree: chapters and zones form the trunk, dungeons branch off,
-- and the current station unfolds into its goals.
---@class GFJourneyTree
---@field frame Frame|table
---@field journey GFJourney|nil
---@field onNodeClick fun(index: number)|nil
---@field onNodeMenu fun(nodes: GFNode[])|nil  right click on a goal
---@field menuHint string|nil
local Tree = {}
Tree.__index = Tree
ns.JourneyTree = Tree

local TOP, BOTTOM = 26, 30
local TRUNK_X, BRANCH_X = 34, 86
local CHAPTER_HEIGHT, STATION_HEIGHT, NOTE_HEIGHT = 38, 48, 26
local STATION_SIZE, GOAL_SIZE, FOCUS_SCALE = 28, 20, 1.3
-- Goals run back and forth in rows, so neighbours are always connected directly.
local GOAL_INDENT, GOAL_STEP, GOAL_ROW = 44, 30, 34
local TRUNK_WIDTH, GOAL_WIDTH = 3, 2
local AHEAD_ALPHA, PASSED_STRENGTH = 0.3, 0.4
local WHEEL_STEP, SCROLL_SPEED = 60, 10
---@type GFNodeKind[]
local COUNTED = { "accept", "complete", "turnin" }

---@param parent Frame|table
---@param width number
---@param height number
---@return GFJourneyTree
function Tree.New(parent, width, height)
    local self = setmetatable({
        width = width, height = height, offset = 0, target = 0, contentHeight = 0,
        links = {}, linkCount = 0, medals = {}, medalCount = 0, texts = {}, textCount = 0,
    }, Tree)
    local frame = CreateFrame("Frame", nil, parent, "BackdropTemplate")
    frame:SetSize(width, height)
    frame:SetClipsChildren(true)
    Theme.Panel(frame, Theme.colors.background)
    frame:EnableMouseWheel(true)
    frame:SetScript("OnMouseWheel", function(_, delta)
        if not ns.Placement.OnWheel(delta) then
            self:ScrollTo(self.target - delta * (IsShiftKeyDown() and height - WHEEL_STEP or WHEEL_STEP))
        end
    end)
    frame:SetScript("OnUpdate", function(_, elapsed) self:Animate(elapsed) end)
    frame:Hide()
    self.frame = frame

    self.content = CreateFrame("Frame", nil, frame)
    self.content:SetSize(width, height)
    self.content:SetPoint("TOPLEFT")
    self.bar = ns.ScrollBar.New(frame, function(share)
        self:ScrollTo(share * (self.contentHeight - self.height))
        self.offset = self.target
        self:PlaceContent()
    end)
    ns.Placement.Forward(frame)
    return self
end

---@param offset number
function Tree:ScrollTo(offset)
    self.target = math.max(0, math.min(self.contentHeight - self.height, offset))
end

---@param elapsed number
function Tree:Animate(elapsed)
    local distance = self.target - self.offset
    if distance == 0 then
        return
    end
    self.offset = math.abs(distance) < 0.5 and self.target
        or self.offset + distance * math.min(1, elapsed * SCROLL_SPEED)
    self:PlaceContent()
end

function Tree:PlaceContent()
    self.content:ClearAllPoints()
    self.content:SetPoint("TOPLEFT", 0, self.offset)
    self.bar:Place(0, self.height, self.contentHeight, self.offset)
end

--- Straight connection. It lights up once the journey reaches `reachedAt`.
---@param x1 number
---@param y1 number
---@param x2 number
---@param y2 number
---@param width number
---@param color GFColor
---@param reachedAt number  node index
function Tree:AddLink(x1, y1, x2, y2, width, color, reachedAt)
    self.linkCount = self.linkCount + 1
    local link = self.links[self.linkCount]
    if not link then
        link = { line = self.content:CreateLine(nil, "BORDER") }
        self.links[self.linkCount] = link
    end
    link.color, link.reachedAt = color, reachedAt
    link.line:SetThickness(width)
    link.line:SetStartPoint("TOPLEFT", self.content, x1, -y1)
    link.line:SetEndPoint("TOPLEFT", self.content, x2, -y2)
    link.line:Show()
end

---@param role GFTextRole
---@param color GFColor
---@param x number
---@param y number  vertical centre
---@param text string
function Tree:AddText(role, color, x, y, text)
    self.textCount = self.textCount + 1
    local label = self.texts[self.textCount]
    if not label then
        label = Theme.Text(self.content, role, color)
        self.texts[self.textCount] = label
    end
    Theme.StyleText(label, role, color)
    label:ClearAllPoints()
    label:SetPoint("LEFT", self.content, "TOPLEFT", x, -y)
    label:SetWidth(self.width - x - 16)
    label:SetText(text)
    label:Show()
end

---@param tree GFJourneyTree
---@param medal Button|table
local function showTooltip(tree, medal)
    ns.Tip:SetOwner(medal, "ANCHOR_RIGHT")
    if medal.node then
        Theme.AddNodeLines(ns.Tip, medal.node)
        if tree.menuHint then
            ns.Tip:AddLine(tree.menuHint, unpack(Theme.colors.muted, 1, 3))
        end
    else
        ns.Tip:SetText(medal.station.title)
    end
    ns.Tip:Show()
end

---@param x number
---@param y number
---@param first number  node index this sign stands for, also where a click leads
---@param last number
---@return Button|table
function Tree:AddMedal(x, y, first, last)
    self.medalCount = self.medalCount + 1
    local medal = self.medals[self.medalCount]
    if not medal then
        medal = Theme.Medal(self.content, "Button")
        medal:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        medal:SetScript("OnEnter", function() showTooltip(self, medal) end)
        medal:SetScript("OnLeave", function() ns.Tip:Hide() end)
        medal:SetScript("OnClick", function(_, button)
            if button == "RightButton" then
                if self.onNodeMenu and medal.node then
                    self.onNodeMenu({ medal.node })
                end
            elseif self.onNodeClick then
                self.onNodeClick(medal.first)
            end
        end)
        self.medals[self.medalCount] = medal
    end
    medal.first, medal.last, medal.y, medal.node, medal.station = first, last, y, nil, nil
    medal:ClearAllPoints()
    medal:SetPoint("CENTER", self.content, "TOPLEFT", x, -y)
    medal:Show()
    return medal
end

--- "! 4  sword 6  ? 5": what a station holds.
---@param station GFStation
---@return string
function Tree:Summary(station)
    ---@type table<GFNodeKind, number>
    local counts = {}
    for index = station.first, station.last do
        local kind = self.journey.nodes[index].kind
        counts[kind] = (counts[kind] or 0) + 1
    end
    local parts = {}
    for _, kind in ipairs(COUNTED) do
        if counts[kind] then
            parts[#parts + 1] = Theme.InlineIcon(kind) .. " " .. counts[kind]
        end
    end
    return table.concat(parts, "   ")
end

---@param station GFStation
---@param x number      of the station's sign
---@param y number      of the station's sign
---@return number height
function Tree:AddGoals(station, x, y)
    local goals = Journey.Goals(self.journey, station)
    local left = x + GOAL_INDENT
    local columns = math.floor((self.width - left - GOAL_STEP) / GOAL_STEP) + 1
    local top = y + STATION_HEIGHT / 2 + GOAL_ROW / 2
    local lastX, lastY = x, top
    for i, index in ipairs(goals) do
        local node = self.journey.nodes[index]
        local row, column = math.floor((i - 1) / columns), (i - 1) % columns
        if row % 2 == 1 then
            column = columns - 1 - column
        end
        local goalX, goalY = left + column * GOAL_STEP, top + row * GOAL_ROW
        if i == 1 then
            self:AddLink(x, y, x, top, GOAL_WIDTH, Theme.colors.accent, index)
        end
        self:AddLink(lastX, lastY, goalX, goalY, GOAL_WIDTH, Theme.colors.accent, index)
        self:AddMedal(goalX, goalY, index, index).node = node
        lastX, lastY = goalX, goalY
    end
    return math.ceil(#goals / columns) * GOAL_ROW
end

--- Builds the whole tree with one unfolded station.
---@param opened number|nil  station index
function Tree:Layout(opened)
    for _, link in ipairs(self.links) do
        link.line:Hide()
    end
    for _, pool in ipairs({ self.medals, self.texts }) do
        for _, region in ipairs(pool) do
            region:Hide()
        end
    end
    self.linkCount, self.medalCount, self.textCount = 0, 0, 0
    self.opened, self.paintedAt = opened, nil

    local journey, y = self.journey, TOP
    local trunkY, lastChapter
    for i, station in ipairs(journey.stations) do
        if station.chapter ~= lastChapter then
            lastChapter = station.chapter
            local chapter = journey.chapters[station.chapter]
            if trunkY then
                self:AddLink(TRUNK_X, trunkY, TRUNK_X, y, TRUNK_WIDTH, Theme.modes.walk, station.first)
            end
            trunkY = y
            self:AddText("heading", Theme.colors.title, TRUNK_X + 24, y, chapter.name)
            local dot = self:AddMedal(TRUNK_X, y, station.first, station.first)
            dot.station, dot.isChapter = { title = chapter.name }, true
            y = y + CHAPTER_HEIGHT
            if #chapter.skippedDungeons > 0 then
                self:AddText("small", Theme.colors.muted, TRUNK_X + 24, y - 14,
                    L.SKIPPED_DUNGEONS:format(table.concat(chapter.skippedDungeons, ", ")))
                y = y + NOTE_HEIGHT
            end
        end

        local isDungeon = station.kind == "dungeon"
        local x, color = TRUNK_X, Theme.modes.walk
        if isDungeon then
            x, color = BRANCH_X, Theme.kinds.dungeon
        end
        self:AddLink(TRUNK_X, trunkY, TRUNK_X, y, TRUNK_WIDTH, Theme.modes.walk, station.first)
        if isDungeon then
            self:AddLink(TRUNK_X, y, x, y, TRUNK_WIDTH, color, station.first)
        end
        trunkY = y
        local medal = self:AddMedal(x, y, station.first, station.last)
        medal.station, medal.isChapter = station, false
        self:AddText("body", isDungeon and color or Theme.colors.bright, x + 24, y - 8, station.title)
        self:AddText("small", Theme.colors.muted, x + 24, y + 9, self:Summary(station))
        if i == opened then
            y = y + self:AddGoals(station, x, y)
        end
        y = y + STATION_HEIGHT
    end
    self.contentHeight = y - STATION_HEIGHT + BOTTOM
    self.content:SetHeight(self.contentHeight)
    self:ScrollTo(self.target)
    self.offset = math.min(self.offset, math.max(0, self.contentHeight - self.height))
    self:PlaceContent()
end

--- Colours everything for the playback position.
---@param index number
---@param goal number|nil
function Tree:Paint(index, goal)
    for i = 1, self.linkCount do
        local link = self.links[i]
        local r, g, b = unpack(link.color)
        link.line:SetColorTexture(r, g, b, link.reachedAt <= index and 1 or AHEAD_ALPHA)
    end
    local focusY
    for i = 1, self.medalCount do
        local medal = self.medals[i]
        if medal.node then
            local icon, color = Theme.Sign(medal.node)
            if medal.first == goal then
                focusY = medal.y
                medal:SetSign(GOAL_SIZE * FOCUS_SCALE, icon, color, Theme.colors.bright)
            else
                medal:SetSign(GOAL_SIZE, icon, color, nil, medal.last <= index and PASSED_STRENGTH or 1)
            end
        elseif medal.isChapter then
            medal:SetSign(14, Theme.Media("disc"), Theme.colors.accent)
        else
            local isCurrent = index >= medal.first and index <= medal.last
            local isDungeon = medal.station.kind == "dungeon"
            local isPassed = medal.last < index
            local icon = isDungeon and "dungeon" or isPassed and "done" or "waypoint"
            local color = isDungeon and Theme.kinds.dungeon or isPassed and Theme.colors.done or Theme.modes.walk
            medal:SetSign(STATION_SIZE, Theme.Media(icon), color, isCurrent and Theme.colors.bright or nil,
                isPassed and PASSED_STRENGTH or 1)
            focusY = focusY or isCurrent and medal.y or nil
        end
    end
    if focusY and (focusY < self.target + GOAL_ROW or focusY > self.target + self.height - GOAL_ROW) then
        self:ScrollTo(focusY - self.height / 3)
    end
end

---@param journey GFJourney|nil
function Tree:SetJourney(journey)
    self.journey, self.opened, self.paintedAt = journey, nil, nil
    self.offset, self.target = 0, 0
end

--- Shows the journey at a playback position.
---@param index number
---@param fraction number
function Tree:Update(index, fraction)
    if not self.journey then
        return
    end
    local station = Journey.StationAt(self.journey, index) or self.opened
    if station ~= self.opened or self.linkCount == 0 then
        self:Layout(station)
    end
    local goal = Journey.GoalAt(self.journey, index, fraction)
    if self.paintedAt ~= index or self.paintedGoal ~= goal then
        self.paintedAt, self.paintedGoal = index, goal
        self:Paint(index, goal)
    end
end
