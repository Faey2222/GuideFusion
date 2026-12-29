local _, ns = ...

local Theme = ns.Theme

-- Progress view with a ring of dots, a title, a smooth bar and the current item.
---@class GFLoader
---@field frame Frame|table
local Loader = {}
Loader.__index = Loader
ns.Loader = Loader

local DOTS, RADIUS, DOT_SIZE = 10, 20, 7
local TURNS_PER_SECOND = 0.8
local BAR_HEIGHT, BAR_INSET = 4, 24
local BAR_SPEED = 8       -- how quickly the bar follows the real progress
local FADE_SECONDS = 0.25

---@param parent Frame|table
---@param width number
---@param height number
---@return GFLoader
function Loader.New(parent, width, height)
    local self = setmetatable({ time = 0, shownShare = 0, share = 0 }, Loader)
    local frame = CreateFrame("Frame", nil, parent)
    frame:SetSize(width, height)
    local ground = Theme.Texture(frame, "BACKGROUND", nil, Theme.colors.background)
    ground:SetAllPoints()
    self.frame = frame

    self.dots = {}
    for i = 1, DOTS do
        local angle = (i - 1) / DOTS * 2 * math.pi
        local dot = frame:CreateTexture(nil, "ARTWORK")
        dot:SetTexture(Theme.Media("disc"))
        dot:SetSize(DOT_SIZE, DOT_SIZE)
        dot:SetPoint("CENTER", frame, "CENTER", RADIUS * math.sin(angle), 52 + RADIUS * math.cos(angle))
        self.dots[i] = dot
    end

    self.title = Theme.Text(frame, "heading", Theme.colors.text)
    self.title:SetPoint("CENTER", 0, 6)
    self.title:SetJustifyH("CENTER")

    self.barWidth = width - 2 * BAR_INSET
    local track = frame:CreateTexture(nil, "BORDER")
    track:SetColorTexture(unpack(Theme.colors.track))
    track:SetSize(self.barWidth, BAR_HEIGHT)
    track:SetPoint("CENTER", 0, -16)
    self.bar = frame:CreateTexture(nil, "ARTWORK")
    self.bar:SetColorTexture(unpack(Theme.colors.accent))
    self.bar:SetSize(1, BAR_HEIGHT)
    self.bar:SetPoint("LEFT", track, "LEFT")

    self.detail = Theme.Text(frame, "small", Theme.colors.muted)
    self.detail:SetPoint("CENTER", 0, -34)
    self.detail:SetWidth(self.barWidth)
    self.detail:SetJustifyH("CENTER")
    self.count = Theme.Text(frame, "small", Theme.colors.muted)
    self.count:SetPoint("CENTER", 0, -50)

    frame:SetScript("OnUpdate", function(_, elapsed) self:Animate(elapsed) end)
    frame:Hide()
    return self
end

---@param elapsed number
function Loader:Animate(elapsed)
    self.time = self.time + elapsed
    for i, dot in ipairs(self.dots) do
        local age = (self.time * TURNS_PER_SECOND - (i - 1) / DOTS) % 1
        local color = Theme.colors.accent
        dot:SetVertexColor(color[1], color[2], color[3], 0.15 + 0.85 * (1 - age) ^ 2)
    end
    self.shownShare = self.shownShare + (self.share - self.shownShare) * math.min(1, elapsed * BAR_SPEED)
    self.bar:SetWidth(math.max(1, self.barWidth * self.shownShare))

    if self.fade then
        self.fade = self.fade - elapsed
        self.frame:SetAlpha(math.max(0, self.fade / FADE_SECONDS))
        if self.fade <= 0 then
            self.fade = nil
            self.frame:Hide()
        end
    end
end

---@param title string
---@param detail string
---@param done number
---@param total number
function Loader:Show(title, detail, done, total)
    if not self.frame:IsShown() then
        self.shownShare = 0
    end
    self.fade = nil
    self.share = total > 0 and done / total or 0
    self.title:SetText(title)
    self.detail:SetText(detail)
    self.count:SetText(done .. " / " .. total)
    self.frame:SetAlpha(1)
    self.frame:Show()
end

--- Fills the bar and fades out.
function Loader:Finish()
    if self.frame:IsShown() and not self.fade then
        self.share, self.fade = 1, FADE_SECONDS
    end
end

function Loader:Hide()
    self.fade = nil
    self.frame:Hide()
end
