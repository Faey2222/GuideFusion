-- Frames that remember size, visibility, scripts and text, enough to click through the UI.
local Frame = {}
local noop = function() end
local function plain(text) return ((text or ""):gsub("|T.-|t", "  "):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) end
Frame.__index = function(_, key)
    return rawget(Frame, key) or (type(key) == "string" and key:match("^%u") and noop) or nil
end
ALL_LINES = {}
local function new(parent) return setmetatable({ parent = parent, shown = true, scripts = {}, level = 1, w = 0, h = 0 }, Frame) end
function Frame:Show() local was = self.shown self.shown = true if not was and self.scripts.OnShow then self.scripts.OnShow(self) end end
function Frame:Hide() local was = self.shown self.shown = false if was and self.scripts.OnHide then self.scripts.OnHide(self) end end
function Frame:SetClipsChildren(v) self.clips = v end
function Frame:SetShown(v) if v then self:Show() else self:Hide() end end
function Frame:IsShown() return self.shown end
function Frame:IsVisible() return self.shown and (self.parent == nil or self.parent:IsVisible()) end
function Frame:SetScript(name, f) self.scripts[name] = f end
function Frame:SetSize(w, h) self.w, self.h = w, h end
function Frame:SetHeight(h) self.h = h end
function Frame:GetHeight() return self.h end
function Frame:GetFrameLevel() return self.level end
function Frame:SetFrameLevel(v) assert(type(v) == "number") self.level = v end
function Frame:GetParent() return self.parent end
function Frame:SetParent(p) self.parent = p end
function Frame:SetThickness(v) assert(v > 0) self.thickness = v end
function Frame:SetBlendMode(v) self.blend = v end
function Frame:GetStringHeight()
    local n, room = 0, self.w > 0 and self.w or 1e9
    for line in (plain(self.text) .. "\n"):gmatch("(.-)\n") do n = n + math.max(1, math.ceil(#line * (self.size or 12) * 0.52 / room)) end
    return (self.size or 12) * 1.2 * n
end
function Frame:SetFrameStrata(v) self.strata = v end
function Frame:GetFrameStrata() return self.strata or "MEDIUM" end
function Frame:SetText(t) assert(t ~= nil) self.text = t end
function Frame:GetText() return self.text end
function Frame:SetWordWrap(v) self.wraps = v end
function Frame:IsTruncated() return false end
function Frame:GetWidth() return self.w end
function Frame:GetStringWidth() local w = 0 for line in (plain(self.text) .. "\n"):gmatch("(.-)\n") do w = math.max(w, #line * (self.size or 12) * 0.52) end return w end
function Frame:SetFont(file, size, flags) assert(file and size and flags) self.size = size end
function Frame:GetFont() return "Fonts\\FRIZQT__.TTF", 12, "" end
function Frame:SetTextColor(r, g, b, a) assert(r and g and b) self.color = { r, g, b, a or 1 } end
function Frame:SetBackdrop() self.backdrop = true end
function Frame:SetBackdropColor(r, g, b, a) self.color = { r, g, b, a or 1 } end
function Frame:SetBackdropBorderColor(r, g, b, a) self.edge = { r, g, b, a or 1 } end
function Frame:SetRotation(v) assert(v == v) self.rotation = v end
local function region(parent, kind, layer)
    local r = new(parent)
    r.kind, r.layer = kind, layer or "ARTWORK"
    parent.regions = parent.regions or {}
    parent.regions[#parent.regions + 1] = r
    return r
end
function Frame:CreateMaskTexture() local mask = region(self, "mask", "ARTWORK") return mask end
function Frame:AddMaskTexture(mask) assert(mask and mask.kind == "mask" and not self.mask) self.mask = mask end
function Frame:CreateTexture(_, layer) return region(self, "texture", layer) end
function Frame:CreateFontString(_, layer) return region(self, "text", layer) end
function Frame:CreateLine(_, layer) local l = region(self, "line", layer) ALL_LINES[#ALL_LINES + 1] = l return l end
function Frame:SetThumbTexture(file) self.thumb = region(self, "texture", "ARTWORK") self.thumb.file = file end
function Frame:GetThumbTexture() return self.thumb end
function Frame:SetValue(v) assert(v == v and v >= 0 and v <= 1, "slider " .. tostring(v)) self.value = v end
function Frame:SetStartPoint(anchor, _, x, y) assert(x == x and y == y) self.anchor = anchor self.sx, self.sy = x, y end
function Frame:SetEndPoint(_, _, x, y) assert(x == x and y == y) self.ex, self.ey = x, y end
function Frame:SetColorTexture(r, g, b, a) assert(r and g and b and a) self.file = "flat" self.color = { r, g, b, a } end
-- Like in the client: the alpha of a texture's colour and SetAlpha are one value.
function Frame:SetVertexColor(r, g, b, a) assert(r and g and b) self.color, self.alpha = { r, g, b, 1 }, a or 1 end
function Frame:SetTexture(file) self.file = file end
function Frame:SetTexCoord(...) local n = select("#", ...) assert(n == 4 or n == 8) for i = 1, n do local v = select(i, ...) assert(v >= 0 and v <= 1) end self.coord = { ... } end
IsInInstance = rawget(_G, "IsInInstance") or function() return MOCK_INSIDE ~= nil, MOCK_INSIDE or "none" end
function Frame:ClearAllPoints() self.points = {} end
function Frame:SetAllPoints(to) self.w, self.h = (to or self.parent).w or 0, (to or self.parent).h or 0 self.points = { { "TOPLEFT", to or self.parent, "TOPLEFT", 0, 0 }, { "BOTTOMRIGHT", to or self.parent, "BOTTOMRIGHT", 0, 0 } } end
function Frame:SetPoint(point, a, b, c, d)
    self.points = self.points or {}
    local to, relative, x, y = self.parent, point, a or 0, b or 0
    if type(a) == "table" then to, relative, x, y = a, b or point, c or 0, d or 0 end
    assert(type(relative) == "string" and type(x) == "number" and type(y) == "number", "bad anchor")
    for i = #self.points, 1, -1 do if self.points[i][1] == point then table.remove(self.points, i) end end
    self.points[#self.points + 1] = { point, to, relative, x, y }
    if type(a) == "number" then self.px, self.py = a, b else self.px, self.py = c, d end
end
function Frame:SetWidth(w) assert(w == w) self.w = w end
function Frame:SetAlpha(a) assert(a >= 0 and a <= 1) self.alpha = a end
function Frame:GetAlpha() return self.alpha or 1 end
function Frame:Click(button) self.scripts.OnClick(self, button or "LeftButton") end
ALL_FRAMES = {}
function CreateFrame(_, name, parent) local f = new(parent) f.level = parent and parent.level + 1 or 1 ALL_FRAMES[#ALL_FRAMES + 1] = f if name then _G[name] = f end return f end
UIParent, GameTooltip, GameFontNormal = new(), new(), new() UIParent:SetSize(1920, 1080)
-- Placement: a window with one anchor, in its own scale like in the client.
function Frame:GetPoint() local p = (self.points or {})[1] if p then return p[1], p[2], p[3], p[4], p[5] end end
function Frame:GetScale() return self.scale or 1 end
function Frame:GetEffectiveScale() return self.scale or 1 end
function Frame:SetScale(v) assert(v > 0) self.scale = v end
function Frame:GetLeft() local p = (self.points or {})[1] return p and (p[1] == "TOPLEFT" or p[1] == "BOTTOMLEFT") and p[4] or 100 end
function Frame:GetRight() return self:GetLeft() + self.w end
function Frame:GetTop() local p = (self.points or {})[1] if p and p[1] == "BOTTOMLEFT" then return p[5] + self.h end return p and p[1] == "TOPLEFT" and p[5] or 700 end
function Frame:GetBottom() local p = (self.points or {})[1] if p and p[1] == "BOTTOMLEFT" then return p[5] end return self:GetTop() - self.h end
function Frame:SetHitRectInsets(l, r, t, b) assert(t >= 0 and b >= 0) self.insets = { t, b } end
function Frame:EnableMouse(v) self.mouse = v end
function Frame:EnableMouseWheel(v) self.wheel = v end
function GetCursorPosition() return MOCK_X, MOCK_Y end
MOCK_X, MOCK_Y = 0, 0
function Frame:HookScript(name, f) local old = self.scripts[name] self.scripts[name] = function(...) if old then old(...) end f(...) end end
function IsControlKeyDown() return MOCK_CONTROL == true end
Minimap = new() Minimap:SetSize(140, 140)
function Minimap:GetZoom() return 0 end
WorldMapFrame = new() WorldMapFrame.shown = false
WorldMapFrame.ScrollContainer = { Child = new(WorldMapFrame) }
WorldMapFrame.ScrollContainer.Child:SetSize(1002, 668)
function WorldMapFrame:GetMapID() return 1411 end
function WorldMapFrame:GetCanvasScale() return 1 end
C_Minimap = {}
function GetMinimapShape() return "ROUND" end
function Frame:SetAttribute(name, value) assert(MOCK_COMBAT ~= true, "protected") self.attributes = self.attributes or {} self.attributes[name] = value end
function Frame:GetAttribute(name) return self.attributes and self.attributes[name] end
function Frame:GetTexture() return self.file end
function Frame:GetScript(name) return self.scripts[name] end
function Frame:IsMouseOver() return MOCK_OVER == true end
function Frame:IsProtected() return self.isProtected == true end
function SetPortraitTexture(texture, unit) texture.file = "portrait:" .. unit end
function GetUnitSpeed() return 0 end
C_Container = setmetatable({ GetContainerNumSlots = function() return 0 end }, getmetatable(C_Container))
SOUNDS_PLAYED = {}
function PlaySoundFile(file) SOUNDS_PLAYED[#SOUNDS_PLAYED + 1] = file:match("([%w-]+)%.ogg$") or error("bad sound " .. file) end
function Minimap:GetCenter() return 100, 100 end
function GetNumGroupMembers() return 0 end
function IsInGroup() return false end
function IsInRaid() return false end
function UnitIsUnit(a, b) return a == b end
