local _, ns = ...

local L, Theme = ns.L, ns.Theme

-- Bar over all levels with two handles. What lies between them is chosen; with both handles
-- at the ends nothing is filtered. A mark with its number shows the level of the character.
--- As a goal it has only one handle: how far the character wants to get.
---@class GFLevelRange
---@field isGoal boolean
---@field frame Frame|table
---@field from number
---@field to number
local Range = {}
Range.__index = Range
ns.LevelRange = Range

local HEIGHT, LINE = 34, 3
local HANDLE, HANDLE_HELD, HALO = 12, 15, 26
local MARK_WIDTH, MARK_HEIGHT, MARK_EDGE = 4, 16, 2
local LABEL_WIDTH, CROSS = 58, 20
-- Middle of the bar and of the numbers above it, from the middle of the row.
local BAR_Y, NUMBER_Y = -6, 9
local NUMBER_WIDTH, OWN_ROOM = 16, 18
-- While dragging, the list follows this often.
local APPLY_SECONDS = 0.08

---@param parent Frame|table
---@param width number
---@param highest number
---@param onChange fun(from: number|nil, to: number|nil)  nil: no limit
---@param isGoal boolean|nil
---@return GFLevelRange
function Range.New(parent, width, highest, onChange, isGoal)
    local self = setmetatable({ from = 1, to = highest, highest = highest, onChange = onChange, clock = 0, isGoal = isGoal == true }, Range)
    local frame = CreateFrame("Frame", nil, parent)
    self.frame = frame
    frame:SetSize(width, HEIGHT)
    local label = Theme.Text(frame, "body", Theme.colors.muted)
    label:SetPoint("LEFT", 0, BAR_Y)
    label:SetText(L.FILTER_LEVEL)

    local bar = CreateFrame("Frame", nil, frame)
    self.bar, self.width = bar, width - LABEL_WIDTH - CROSS - HANDLE
    bar:SetPoint("LEFT", LABEL_WIDTH, 0)
    bar:SetSize(self.width, HEIGHT)
    bar:EnableMouse(true)
    bar:EnableMouseWheel(true)
    local track = Theme.Texture(bar, "BACKGROUND", nil, Theme.colors.track)
    track:SetPoint("LEFT", 0, BAR_Y)
    track:SetSize(self.width, LINE)
    self.fill = Theme.Texture(bar, "BORDER", nil, Theme.colors.accent)
    self.fill:SetHeight(LINE)
    -- Upright, so nobody takes it for a handle, and with a dark edge that parts it from the bar.
    local edge = Theme.Texture(bar, "BORDER", nil, Theme.colors.background)
    edge:SetDrawLayer("BORDER", 2)
    edge:SetSize(MARK_WIDTH + MARK_EDGE * 2, MARK_HEIGHT)
    local mark = Theme.Texture(bar, "ARTWORK", nil, Theme.colors.accent)
    mark:SetSize(MARK_WIDTH, MARK_HEIGHT)
    local own = Theme.Text(bar, "body", Theme.colors.accent)
    own:SetJustifyH("CENTER")
    self.own = { edge = edge, mark = mark, number = own }

    ---@param key "from"|"to"
    ---@return table
    local function handle(key)
        local halo = Theme.Texture(bar, "ARTWORK", Theme.Media("glow"), Theme.colors.accent)
        halo:SetSize(HALO, HALO)
        halo:Hide()
        local disc = Theme.Texture(bar, "OVERLAY", Theme.Media("disc"), Theme.colors.bright)
        disc:SetSize(HANDLE, HANDLE)
        local number = Theme.Text(bar, "small", Theme.colors.bright)
        number:SetJustifyH("CENTER")
        return { key = key, disc = disc, halo = halo, number = number }
    end
    self.handles = { from = handle("from"), to = handle("to") }

    self.cross = Theme.GlyphButton(frame, CROSS, "close", function() self:Set(1, highest) end,
        function(tooltip) tooltip:SetText(L.FILTER_CLEAR) end)
    self.cross:SetPoint("RIGHT", 0, BAR_Y)

    bar:SetScript("OnMouseDown", function(_, button)
        if button == "LeftButton" then
            self.held = self:Nearest(self:CursorX())
            self:Follow()
        end
    end)
    bar:SetScript("OnMouseUp", function() self:Release() end)
    bar:SetScript("OnHide", function() self:Release() end)
    bar:SetScript("OnEnter", function()
        self.isOver = true
        ns.Tip:SetOwner(bar, "ANCHOR_TOP")
        ns.Tip:SetText(isGoal and L.IDEAL_GOAL or L.FILTER_RANGE)
        local r, g, b = unpack(Theme.colors.text)
        ns.Tip:AddLine((isGoal and L.IDEAL_GOAL_HINT or L.FILTER_RANGE_HINT):format(UnitLevel("player")), r, g, b, true)
        ns.Tip:Show()
    end)
    bar:SetScript("OnLeave", function()
        self.isOver = false
        ns.Tip:Hide()
        self:Paint()
    end)
    bar:SetScript("OnMouseWheel", function(_, delta)
        if ns.Placement.OnWheel(delta) then
            return
        end
        local key = self:Nearest(self:CursorX())
        self:Move(key, self[key] + (delta > 0 and 1 or -1))
        self:Apply()
    end)
    bar:SetScript("OnUpdate", function(_, elapsed)
        if self.held then
            self.clock = self.clock + elapsed
            self:Follow()
        elseif self.isOver then
            self:Paint()
        end
    end)
    frame:SetScript("OnShow", function() self:Paint() end)
    self:Paint()
    return self
end

---@return number pixels  from the left end of the bar
function Range:CursorX()
    local x = GetCursorPosition()
    return x / self.bar:GetEffectiveScale() - (self.bar:GetLeft() or 0)
end

---@param level number
---@return number pixels
function Range:Position(level)
    return (level - 1) / (self.highest - 1) * self.width
end

--- The handle the mouse means.
---@param x number
---@return "from"|"to"
function Range:Nearest(x)
    if self.isGoal then
        return "to"
    end
    local from, to = self:Position(self.from), self:Position(self.to)
    if self.from == self.to then
        -- One lies above the other: the side of the mouse decides, or where there is room.
        return (self.to == self.highest or x < from and self.from > 1) and "from" or "to"
    end
    return math.abs(x - from) <= math.abs(x - to) and "from" or "to"
end

---@param key "from"|"to"
---@param level number
function Range:Move(key, level)
    level = math.max(1, math.min(self.highest, level))
    self[key] = key == "from" and math.min(level, self.to) or key == "to" and math.max(level, self.isGoal and math.min(self.highest, self.from + 1) or self.from)
    self:Paint()
end

function Range:Follow()
    local share = self:CursorX() / self.width
    self:Move(self.held, math.floor(share * (self.highest - 1) + 1.5))
    if self.clock >= APPLY_SECONDS then
        self.clock = 0
        self:Apply()
    end
end

function Range:Release()
    if self.held then
        self.held = nil
        self:Paint()
        self:Apply()
    end
end

--- Tells about a new range, once.
function Range:Apply()
    if self.isGoal then
        if self.to ~= self.appliedTo then
            self.appliedTo = self.to
            self.onChange(nil, self.to)
        end
        return
    end
    local from = self.from > 1 and self.from or nil
    local to = self.to < self.highest and self.to or nil
    if from ~= self.appliedFrom or to ~= self.appliedTo then
        self.appliedFrom, self.appliedTo = from, to
        self.onChange(from, to)
    end
end

---@param from number
---@param to number
function Range:Set(from, to)
    self.from, self.to = from, to
    self:Paint()
    self:Apply()
end

--- Shows a goal without telling about it.
---@param level number  of the character
---@param target number
function Range:SetGoal(level, target)
    if self.held then
        return -- the hand on the handle knows better
    end
    self.from, self.to, self.appliedTo = level, target, target
    self:Paint()
end

function Range:Paint()
    local isActive = self.isGoal or self.from > 1 or self.to < self.highest
    local left, right = self:Position(self.from), self:Position(self.to)
    self.fill:SetPoint("LEFT", left, BAR_Y)
    self.fill:SetWidth(math.max(1, right - left))
    local accent, muted = Theme.colors.accent, Theme.colors.muted
    self.fill:SetVertexColor(unpack(isActive and accent or muted))
    self.cross:SetShown(isActive and not self.isGoal)

    local over = self.held or self.isOver and self:Nearest(self:CursorX())
    local level = math.min(self.highest, UnitLevel("player"))
    for key, handle in pairs(self.handles) do
        local x, isLit = self:Position(self[key]), key == over
        local size = isLit and HANDLE_HELD or HANDLE
        handle.disc:SetSize(size, size)
        handle.disc:SetPoint("CENTER", self.bar, "LEFT", x, BAR_Y)
        handle.halo:SetPoint("CENTER", self.bar, "LEFT", x, BAR_Y)
        handle.halo:SetShown(isLit)
        handle.number:SetText(tostring(self[key]))
        handle.number:SetTextColor(unpack(self[key] == level and accent or (isActive or isLit) and Theme.colors.bright or muted))
    end
    -- Handles close to each other push their numbers apart. The same level is shown once.
    local push = math.max(0, NUMBER_WIDTH - (right - left)) / 2
    local isSame = self.from == self.to
    self.handles.from.number:SetPoint("CENTER", self.bar, "LEFT", isSame and left or left - push, NUMBER_Y)
    self.handles.to.number:SetPoint("CENTER", self.bar, "LEFT", right + push, NUMBER_Y)
    self.handles.to.number:SetShown(not isSame)
    if self.isGoal then
        self.handles.from.disc:Hide()
        self.handles.from.number:Hide()
    end

    -- A handle at the own level carries the number itself, one beside it needs the room.
    local x, own = self:Position(level), self.own
    local isFree = (self.isGoal or level ~= self.from) and level ~= self.to
    for _, part in ipairs({ own.edge, own.mark }) do
        part:SetPoint("CENTER", self.bar, "LEFT", x, BAR_Y)
        part:SetShown(isFree)
    end
    own.number:SetText(tostring(level))
    own.number:SetPoint("CENTER", self.bar, "LEFT", x, NUMBER_Y)
    own.number:SetShown(isFree and (self.isGoal or math.abs(x - left + push) >= OWN_ROOM) and math.abs(x - right - push) >= OWN_ROOM)
end
