local addonName, ns = ...

-- Look of the window: night ground, header band, underlined tabs, round map pins and
-- one card for the current goal, in dark blue with a cyan accent.
---@class GFTheme
local Theme = {}
ns.Theme = Theme

---@alias GFColor number[] r, g, b, a

local FLAT = "Interface\\Buttons\\WHITE8X8"
local MEDIA = "Interface\\AddOns\\" .. addonName .. "\\Media\\"
-- The frame stands around the window and covers one pixel of it.
local BORDER_SIZE, BORDER_SLICE, BORDER_LEVELS, BORDER_OUTSIDE = 20, 40 / 128, 60, 7
local SHADOW_SIZE, SHADOW_OUTSIDE, SHADOW_SLICE = 22, 16, 20 / 64

local TAB_ICON = 12
local BADGE_HEIGHT, BADGE_PADDING, WIDEST_LEVELS = 17, 6, "50-60"
local BADGE_GAP = 8
local BUTTON_PADDING, BUTTON_HEIGHT = 16, 28
-- Labels with round corners: part of the picture that belongs to an end, strength of ground and edge.
local CARD_CORNER = 8
local ROUND_SHARE, LABEL_GROUND, LABEL_EDGE = 0.25, 0.12, 0.42
local CHIP_PADDING, CHIP_HEIGHT, SEARCH_HEIGHT = 9, 20, 28

---@param name string
---@return string
function Theme.Media(name)
    return MEDIA .. name
end

---@param rgb string  "RRGGBB"
---@param alpha number|nil
---@return GFColor
local function hex(rgb, alpha)
    local r, g, b = rgb:match("(%x%x)(%x%x)(%x%x)")
    return { tonumber(r, 16) / 255, tonumber(g, 16) / 255, tonumber(b, 16) / 255, alpha or 1 }
end

---@type table<string, GFColor>
Theme.colors = {
    background = hex("0D0F20", 0.985),
    sidebar = hex("04050F", 0.55),
    column = hex("04050F", 0.28),
    band = hex("3A3C78", 0.75),
    facet = hex("8FB4FF", 0.22),
    panel = hex("171A32"),
    border = hex("A9B4F0", 0.15),
    solidBorder = hex("343A58"), -- the same beside a map, which would shine through
    hover = hex("18D2FF", 0.09),
    selected = hex("18D2FF", 0.2),
    track = hex("2A2E4C"),
    -- Experience still to come. The first one is the colour of no class, so it can be told from every ring.
    worth = hex("48B09A"),
    rested = hex("4A5FA8"),
    restedText = hex("8FA2E8"),
    sunken = hex("080A18"),
    field = hex("0B0E22", 0.72),
    timer = hex("18D2FF", 0.32),
    quiet = hex("8E9BE0", 0.06),
    card = hex("141E38", 0.7),
    hint = hex("CDBB82"),
    title = hex("18D2FF"),
    accent = hex("18D2FF"),
    action = hex("0E6FDB"),
    actionHover = hex("1184FF"),
    text = hex("D2D2DC"),
    bright = hex("FFFFFF"),
    muted = hex("9E9EB8"),
    done = hex("00D926"),
    shade = hex("000005", 0.75),
}

-- The same colours for guides that another addon has put together, so they are told apart from
-- the own way at a glance: a warm dark ground with bronze.
---@type table<string, GFColor>
Theme.bronze = {
    background = hex("17100C", 0.985),
    column = hex("0B0603", 0.3),
    band = hex("7D4B26", 0.7),
    facet = hex("FFC08A", 0.22),
    panel = hex("2A1D15"),
    border = hex("F0C8A0", 0.16),
    hover = hex("E09A58", 0.1),
    selected = hex("E09A58", 0.24),
    track = hex("46342A"),
    sunken = hex("0F0906"),
    timer = hex("E09A58", 0.3),
    accent = hex("E09A58"),
    text = hex("DDD5CD"),
    muted = hex("B3A294"),
}
for name, color in pairs(Theme.colors) do
    Theme.bronze[name] = Theme.bronze[name] or color
end

-- And for problems: dark red.
---@type table<string, GFColor>
Theme.alarm = {
    background = hex("1C0A10", 0.985), band = hex("8E2A34", 0.75), facet = hex("FF9A92", 0.24), border = hex("FFA59C", 0.2),
    accent = hex("FF6B5E"), text = hex("EBD9D8"), muted = hex("BF9A9A"),
}
for name, color in pairs(Theme.colors) do
    Theme.alarm[name] = Theme.alarm[name] or color
end

-- Colours of what belongs to the active guide: the step window, its tabs and the arrow. The
-- entries stay the same tables and only change what is in them, so everything that is drawn
-- anew has the right colour; what is drawn once is in the list below.
---@type table<string, GFColor>
Theme.guide = {}
---@type table<GFColor, boolean>
local isGuideColor = {}
for name, color in pairs(Theme.colors) do
    Theme.guide[name] = { unpack(color) }
    isGuideColor[Theme.guide[name]] = true
end
Theme.isForeign = false
---@type fun()[]
local repaints = {}

--- Takes over the colours of the active guide.
---@param isForeign boolean  put together by another addon
---@return boolean isChanged
function Theme.UseGuide(isForeign)
    if isForeign == Theme.isForeign then
        return false
    end
    Theme.isForeign = isForeign
    for name, color in pairs(isForeign and Theme.bronze or Theme.colors) do
        for i = 1, 4 do
            Theme.guide[name][i] = color[i]
        end
    end
    for _, repaint in ipairs(repaints) do
        repaint()
    end
    return true
end

---@type table<GFTravelMode, GFColor>
Theme.modes = {
    walk = hex("18D2FF"),
    fly = hex("CE7BFF"),
    hearth = hex("00FF25"),
    ship = hex("FFFFFF"),
    death = hex("8088A8"),
}

---@type table<GFNodeKind, GFColor>
Theme.kinds = {
    path = hex("B8BED7"),
    travel = hex("CE7BFF"),
    complete = hex("FF7A4D"),
    accept = hex("FCDC00"),
    turnin = hex("00FF25"),
    dungeon = hex("DB2EEF"),
    target = hex("FF5C8A"),
    corpse = hex("FF3D33"),
}

-- How well the levels of a guide fit. As light and as strong as the blue beside them.
---@type table<"now"|"soon"|"late", GFColor>
Theme.fit = { now = hex("58DA98"), soon = hex("F2C44A"), late = hex("F67A6C") }

--- Colours a player can choose for the way on foot.
---@type table<string, GFColor>
Theme.lineColors = {
    cyan = Theme.modes.walk, gold = hex("FFC83D"), green = hex("4DF07A"), pink = hex("FF6FB5"), white = hex("FFFFFF"),
}

--- Colour of a route line.
---@param mode GFTravelMode
---@param isForeign boolean|nil  leads along a guide of another addon
---@param isToCorpse boolean|nil  the character is dead
---@return GFColor
function Theme.LegColor(mode, isForeign, isToCorpse)
    if isToCorpse then
        return Theme.kinds.corpse
    end
    local choice = ns.Settings.Get("lineColor")
    -- Another colour than the usual one was picked by the player and stays.
    if mode == "walk" and isForeign and choice == "cyan" then
        return Theme.bronze.accent
    end
    return mode == "walk" and Theme.lineColors[choice] or Theme.modes[mode]
end

---@type table<GFTravelMode, string>
local MODE_ICONS = {
    walk = "waypoint", fly = "flight", hearth = "hearth", ship = "ship", death = "grave",
}
---@type table<GFNodeKind, string>
local KIND_ICONS = {
    path = "waypoint", accept = "accept", complete = "objective",
    turnin = "turnin", dungeon = "dungeon", target = "target", corpse = "grave",
}

--- Icon and colour of what happens at a node.
---@param node GFNode
---@return string icon
---@return GFColor color
function Theme.Sign(node)
    return Theme.Media(Theme.SignName(node)),
        node.kind == "travel" and Theme.modes[node.mode] or Theme.kinds[node.kind]
end

---@param node GFNode
---@return string  Media name
function Theme.SignName(node)
    return node.kind == "travel" and MODE_ICONS[node.mode] or KIND_ICONS[node.kind]
end

--- What happens at a node, in a few words.
---@param node GFNode
---@return string
function Theme.SignText(node)
    local L = ns.L
    if node.kind == "dungeon" then
        return L.DUNGEON .. ": " .. node.dungeon
    end
    if node.kind == "target" or node.kind == "travel" and node.title then
        return node.title
    end
    return L[(node.kind == "travel" or node.kind == "path") and "MODE_" .. node.mode or "KIND_" .. node.kind]
end

--- Sign of a node for use inside a text.
---@param node GFNode|table
---@return string
function Theme.InlineSign(node)
    local _, color = Theme.Sign(node)
    return Theme.InlineMedia(Theme.SignName(node), color)
end

--- One of the own icons for use inside a text.
---@param name string  Media name
---@param color GFColor
---@return string
function Theme.InlineMedia(name, color)
    return ("|T%s:12:12:0:0:64:64:0:64:0:64:%d:%d:%d|t"):format(Theme.Media(name), color[1] * 255, color[2] * 255, color[3] * 255)
end

---@param text string
---@return string
function Theme.WithoutColors(text)
    return (text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
end

--- Several lines as one, without the signs in front of them.
---@param text string
---@return string
function Theme.OneLine(text)
    text = strtrim((text:gsub("|T.-|t%s*", "")))
    return (text:gsub("%s*\n%s*", Theme.InColor("  ·  ", Theme.colors.muted)))
end

--- The whole text in one colour, whatever colours it brought along.
---@param text string
---@param color GFColor
---@return string
function Theme.InColor(text, color)
    return ("|cff%02x%02x%02x%s|r"):format(color[1] * 255, color[2] * 255, color[3] * 255, Theme.WithoutColors(text))
end

---@param kind GFNodeKind
---@return string
function Theme.InlineIcon(kind)
    return Theme.InlineSign({ kind = kind })
end

--- Describes a node in a tooltip.
---@param tooltip table
---@param node GFNode
function Theme.AddNodeLines(tooltip, node)
    local _, color = Theme.Sign(node)
    tooltip:AddLine(Theme.SignText(node), unpack(color, 1, 3))
    if node.text then
        tooltip:AddLine(ns.Names.Translate(node.text))
    end
end

---@alias GFTextRole "display"|"title"|"place"|"heading"|"body"|"note"|"small"|"tab"|"tiny"
---@type table<GFTextRole, number>
local TEXT_SIZES = { display = 23, title = 17, place = 15, heading = 14, body = 13, note = 12, small = 11, tab = 9, tiny = 8 }

--- "+2.3 levels", nil if it is next to nothing.
---@param levels number
---@return string|nil
function Theme.LevelGain(levels)
    if levels < 0.05 then
        return nil
    end
    return ns.L.GAIN:format((("%.1f"):format(levels):gsub("%.", ns.L.DECIMAL)))
end

--- What the player has chosen for the text of the steps.
---@return number
function Theme.StepTextScale()
    return ns.Settings.Get("trackerText") / 100
end

---@param text FontString|table
---@param role GFTextRole
---@param color GFColor
---@param scale number|nil  1 without
function Theme.StyleText(text, role, color, scale)
    local font = GameFontNormal:GetFont()
    text:SetFont(font, TEXT_SIZES[role] * (scale or 1), "")
    text:SetTextColor(unpack(color))
end

---@param parent Frame|table
---@param role GFTextRole
---@param color GFColor
---@return FontString|table
function Theme.Text(parent, role, color)
    local text = parent:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    Theme.StyleText(text, role, color)
    if isGuideColor[color] then
        repaints[#repaints + 1] = function() text:SetTextColor(unpack(color)) end
    end
    text:SetJustifyH("LEFT")
    text:SetWordWrap(false)
    return text
end

---@param parent Frame|table
---@param layer string
---@param file string|nil  flat colour without
---@param color GFColor
---@return Texture|table
function Theme.Texture(parent, layer, file, color)
    local texture = parent:CreateTexture(nil, layer)
    texture:SetTexture(file or FLAT)
    texture:SetVertexColor(unpack(color))
    -- SetAlpha takes the place of the colour's own, so whoever uses it has to multiply.
    texture.strength = color[4] or 1
    if isGuideColor[color] then
        repaints[#repaints + 1] = function()
            texture:SetVertexColor(unpack(color))
            texture.strength = color[4]
        end
    end
    return texture
end

---@param frame Frame|table
---@param color GFColor
function Theme.Panel(frame, color)
    frame:SetBackdrop({ bgFile = FLAT, edgeFile = FLAT, edgeSize = 1 })
    local function paint()
        frame:SetBackdropColor(unpack(color))
        frame:SetBackdropBorderColor(unpack(isGuideColor[color] and Theme.guide.border or Theme.colors.border))
    end
    paint()
    if isGuideColor[color] then
        repaints[#repaints + 1] = paint
    end
end

--- Frames another frame with one texture in eight slices; the middle stays empty.
---@param shell Frame|table  covers the area the texture is stretched over
---@param layer string
---@param file string   Media name
---@param color GFColor
---@param near number   0..0.5, part of the texture that belongs to a corner
---@param size number   of a corner on the screen
local function addSlices(shell, layer, file, color, near, size)
    local far = 1 - near

    ---@param left number
    ---@param right number
    ---@param top number
    ---@param bottom number
    ---@return Texture|table
    local function slice(left, right, top, bottom)
        local texture = Theme.Texture(shell, layer, Theme.Media(file), color)
        texture:SetTexCoord(left, right, top, bottom)
        texture:SetSize(size, size)
        if isGuideColor[color] and file == "frame" then
            local function paint()
                texture:SetTexture(Theme.Media(Theme.isForeign and "frame-bronze" or file))
            end
            paint()
            repaints[#repaints + 1] = paint
        end
        return texture
    end
    local topLeft, topRight = slice(0, near, 0, near), slice(far, 1, 0, near)
    local bottomLeft, bottomRight = slice(0, near, far, 1), slice(far, 1, far, 1)
    topLeft:SetPoint("TOPLEFT")
    topRight:SetPoint("TOPRIGHT")
    bottomLeft:SetPoint("BOTTOMLEFT")
    bottomRight:SetPoint("BOTTOMRIGHT")
    local top, bottom = slice(near, far, 0, near), slice(near, far, far, 1)
    top:SetPoint("TOPLEFT", topLeft, "TOPRIGHT")
    top:SetPoint("BOTTOMRIGHT", topRight, "BOTTOMLEFT")
    bottom:SetPoint("TOPLEFT", bottomLeft, "TOPRIGHT")
    bottom:SetPoint("BOTTOMRIGHT", bottomRight, "BOTTOMLEFT")
    local left, right = slice(0, near, near, far), slice(far, 1, near, far)
    left:SetPoint("TOPLEFT", topLeft, "BOTTOMLEFT")
    left:SetPoint("BOTTOMRIGHT", bottomLeft, "TOPRIGHT")
    right:SetPoint("TOPLEFT", topRight, "BOTTOMLEFT")
    right:SetPoint("BOTTOMRIGHT", bottomRight, "TOPRIGHT")
end

--- Ground and edge of a box with slightly round corners, of any height.
---@param frame Frame|table
---@param color GFColor
function Theme.Card(frame, color)
    local middle = Theme.Texture(frame, "BACKGROUND", nil, color)
    middle:SetPoint("TOPLEFT", CARD_CORNER, -CARD_CORNER)
    middle:SetPoint("BOTTOMRIGHT", -CARD_CORNER, CARD_CORNER)
    addSlices(frame, "BACKGROUND", "button", color, ROUND_SHARE, CARD_CORNER)
    Theme.CardEdge(frame)
end

---@param frame Frame|table
function Theme.CardEdge(frame)
    addSlices(frame, "BORDER", "button-edge", Theme.colors.border, ROUND_SHARE, CARD_CORNER)
end

--- Soft shadow around a window.
---@param frame Frame|table
function Theme.Shadow(frame)
    local shadow = CreateFrame("Frame", nil, frame)
    shadow:SetFrameLevel(math.max(0, frame:GetFrameLevel() - 1))
    shadow:SetPoint("TOPLEFT", -SHADOW_OUTSIDE, SHADOW_OUTSIDE - 4)
    shadow:SetPoint("BOTTOMRIGHT", SHADOW_OUTSIDE, -SHADOW_OUTSIDE - 4)
    addSlices(shadow, "BACKGROUND", "shadow", Theme.colors.shade, SHADOW_SLICE, SHADOW_SIZE)
end

--- Hairline with a small gem at each corner, the same around every window. Lies above the
--- content and lets the mouse through.
---@param frame Frame|table
---@param colors table<string, GFColor>|nil  Theme.guide to follow the active guide
---@return Frame|table
function Theme.Border(frame, colors, file)
    local outside = BORDER_OUTSIDE
    local border = CreateFrame("Frame", nil, frame)
    border:SetFrameLevel(frame:GetFrameLevel() + BORDER_LEVELS)
    border:SetPoint("TOPLEFT", -outside, outside)
    border:SetPoint("BOTTOMRIGHT", outside, -outside)
    border:EnableMouse(false)
    addSlices(border, "OVERLAY", file or "frame", (colors or Theme.colors).bright, BORDER_SLICE, BORDER_SIZE)
    return border
end

--- Hairline between two areas.
---@param parent Frame|table
---@param colors table<string, GFColor>|nil
---@return Texture|table
function Theme.Rule(parent, colors)
    local rule = Theme.Texture(parent, "ARTWORK", nil, (colors or Theme.colors).border)
    rule:SetSize(1, 1)
    return rule
end

--- Thin bar that shows how far something is. SetShare(0..1) moves it.
---@param parent Frame|table
---@param width number
---@param height number
---@param colors table<string, GFColor>|nil
---@return Frame|table
function Theme.Bar(parent, width, height, colors)
    colors = colors or Theme.colors
    local bar = CreateFrame("Frame", nil, parent)
    bar:SetSize(width, height)
    Theme.Texture(bar, "BACKGROUND", nil, colors.track):SetAllPoints()
    bar.fill = Theme.Texture(bar, "ARTWORK", nil, colors.accent)
    bar.fill:SetPoint("TOPLEFT")
    bar.fill:SetPoint("BOTTOMLEFT")
    ---@param share number
    function bar:SetShare(share)
        local from = self.drawnShare or 0
        ns.Motion.Run(self, ns.Motion.GROW, function(progress)
            self.drawnShare = from + (share - from) * progress
            self.fill:SetWidth(math.max(1, self:GetWidth() * self.drawnShare))
        end)
    end
    bar.fill:SetWidth(1)
    return bar
end

--- Part of a disc that fills clockwise from the top. Whatever lies on its middle makes a ring of it.
---@param parent Frame|table
---@param size number
---@param level number  how far above the parent
---@return { SetShare: fun(self: table, share: number), SetColor: fun(self: table, color: GFColor), SetSize: fun(self: table, size: number), share: number }
function Theme.Sector(parent, size, level)
    local sector = { share = 0, parts = {} }
    ---@param side string
    ---@return Texture|table
    local function newHalf(side)
        local window = CreateFrame("Frame", nil, parent)
        window:SetFrameLevel(parent:GetFrameLevel() + level)
        window:SetPoint("TOP" .. side, parent, "TOP" .. side)
        window:SetClipsChildren(true)
        local holder = CreateFrame("Frame", nil, window)
        holder:SetFrameLevel(parent:GetFrameLevel() + level)
        holder:SetPoint("TOP" .. side)
        sector.parts[#sector.parts + 1] = { window = window, holder = holder }
        local texture = Theme.Texture(holder, "ARTWORK", Theme.Media("half"), Theme.colors.bright)
        texture:SetAllPoints()
        return texture
    end
    -- The left half of the disc stands behind both windows. Turned by up to a half turn it comes out at the right, and
    -- from there on at the left.
    sector.right, sector.left = newHalf("RIGHT"), newHalf("LEFT")

    ---@param share number
    function sector:SetShare(share)
        self.share = math.max(0, math.min(1, share))
        local angle = self.share * 2 * math.pi
        self.right:SetRotation(-math.min(angle, math.pi))
        self.left:SetRotation(-math.max(angle, math.pi))
        self.right:SetShown(self.share > 0)
        self.left:SetShown(self.share > 0.5)
    end

    ---@param wanted number
    function sector:SetSize(wanted)
        for _, part in ipairs(self.parts) do
            part.window:SetSize(wanted / 2, wanted)
            part.holder:SetSize(wanted, wanted)
        end
    end
    sector:SetSize(size)

    ---@param color GFColor
    function sector:SetColor(color)
        self.right:SetVertexColor(unpack(color))
        self.left:SetVertexColor(unpack(color))
    end
    return sector
end

--- Ground behind the head of a window: light from above on the facets of a diamond.
---@param parent Frame|table
---@param height number
---@param share number  0..1, part of the picture that is wide enough
---@param colors table<string, GFColor>|nil
---@return { SetPoint: fun(self: table, ...: any), SetShown: fun(self: table, isShown: boolean), SetAlpha: fun(self: table, alpha: number) }
function Theme.Facets(parent, height, share, colors)
    colors = colors or Theme.colors
    local light = Theme.Texture(parent, "BORDER", Theme.Media("header"), colors.band)
    light:SetHeight(height)
    local facets = Theme.Texture(parent, "BORDER", Theme.Media("facets"), colors.facet)
    facets:SetTexCoord(0, share, 0, 1)
    facets:SetAllPoints(light)
    return {
        SetPoint = function(_, ...) light:SetPoint(...) end,
        SetHeight = function(_, value) light:SetHeight(value) end,
        SetShown = function(_, isShown)
            light:SetShown(isShown)
            facets:SetShown(isShown)
        end,
        SetAlpha = function(_, alpha)
            light:SetAlpha(alpha * light.strength)
            facets:SetAlpha(alpha * facets.strength)
        end,
    }
end

--- One texture in three parts, whose ends keep their form at every width.
---@param parent Frame|table
---@param layer string
---@param file string    Media name
---@param color GFColor
---@param size number    width of an end
---@param share number   0..0.5, part of the texture that belongs to an end
---@return fun(r: number, g: number, b: number, a: number) setColor
function Theme.Stretched(parent, layer, file, color, size, share)
    local left = Theme.Texture(parent, layer, Theme.Media(file), color)
    left:SetPoint("TOPLEFT")
    left:SetPoint("BOTTOMLEFT")
    left:SetWidth(size)
    left:SetTexCoord(0, share, 0, 1)
    local right = Theme.Texture(parent, layer, Theme.Media(file), color)
    right:SetPoint("TOPRIGHT")
    right:SetPoint("BOTTOMRIGHT")
    right:SetWidth(size)
    right:SetTexCoord(1 - share, 1, 0, 1)
    local middle = Theme.Texture(parent, layer, Theme.Media(file), color)
    middle:SetPoint("TOPLEFT", left, "TOPRIGHT")
    middle:SetPoint("BOTTOMRIGHT", right, "BOTTOMLEFT")
    middle:SetTexCoord(math.min(share, 0.49), math.max(1 - share, 0.51), 0, 1)
    return function(r, g, b, a)
        for _, texture in ipairs({ left, middle, right }) do
            texture:SetVertexColor(r, g, b, a)
        end
    end
end

--- Ground and edge of a small label with round corners.
---@param frame Frame|table
---@param height number
---@return fun(color: GFColor) tint
local function roundLabel(frame, height)
    local size = math.floor(height * ROUND_SHARE + 0.5) -- whole, or a seam shows between the parts
    local ground = Theme.Stretched(frame, "BACKGROUND", "round", Theme.colors.text, size, ROUND_SHARE)
    local edge = Theme.Stretched(frame, "BORDER", "round-edge", Theme.colors.text, size, ROUND_SHARE)
    return function(color)
        ground(color[1], color[2], color[3], LABEL_GROUND)
        edge(color[1], color[2], color[3], LABEL_EDGE)
    end
end

--- Rounded label for a property. SetChip(text, color) fills it and returns its width.
---@param parent Frame|table
---@return table
function Theme.Chip(parent)
    local chip = CreateFrame("Frame", nil, parent)
    local tint = roundLabel(chip, CHIP_HEIGHT)
    chip.label = Theme.Text(chip, "small", Theme.colors.text)
    chip.label:SetPoint("CENTER")
    ---@param text string|nil  hides it without
    ---@param color GFColor
    ---@return number width
    function chip:SetChip(text, color)
        self:SetShown(text ~= nil)
        self.label:SetText(text or "")
        self.label:SetTextColor(unpack(color))
        tint(color)
        self:SetSize(math.ceil(self.label:GetStringWidth()) + CHIP_PADDING * 2, CHIP_HEIGHT)
        return text and self:GetWidth() or 0
    end
    return chip
end

--- Ground of a field in which something is entered or set, as round as the buttons.
---@param frame Frame|table
---@param height number
---@return fun(isLit: boolean) light  for the edge
function Theme.Field(frame, height)
    local size = height * ROUND_SHARE
    Theme.Stretched(frame, "BACKGROUND", "button", Theme.colors.field, size, ROUND_SHARE)
    local tint = Theme.Stretched(frame, "BORDER", "button-edge", Theme.colors.border, size, ROUND_SHARE)
    return function(isLit)
        tint(unpack(isLit and Theme.colors.accent or Theme.colors.border))
    end
end

--- Field to search in. Escape and the cross empty it.
---@param parent Frame|table
---@param width number
---@param hint string
---@param onChange fun(query: string)  without spaces around
---@return Frame|table  with `box`
function Theme.SearchField(parent, width, hint, onChange)
    local frame = CreateFrame("Frame", nil, parent)
    frame:SetSize(width, SEARCH_HEIGHT)
    local light = Theme.Field(frame, SEARCH_HEIGHT)
    local icon = Theme.Texture(frame, "ARTWORK", Theme.Media("search"), Theme.colors.muted)
    icon:SetSize(13, 13)
    icon:SetPoint("LEFT", 9, 0)
    local label = Theme.Text(frame, "body", Theme.colors.muted)
    label:SetPoint("LEFT", 29, 0)
    label:SetPoint("RIGHT", -8, 0)
    label:SetText(hint)
    local box = CreateFrame("EditBox", nil, frame)
    frame.box = box
    box:SetPoint("TOPLEFT", 29, 0)
    box:SetPoint("BOTTOMRIGHT", -26, 0)
    box:SetFontObject(GameFontHighlight)
    box:SetAutoFocus(false)
    box:SetMaxLetters(60)
    local function clear()
        box:SetText("")
        box:ClearFocus()
    end
    local cross = Theme.GlyphButton(frame, 20, "close", clear, function(tooltip) tooltip:SetText(ns.L.SEARCH_CLEAR) end)
    cross:SetPoint("RIGHT", -4, 0)
    cross:Hide()
    local query = ""
    box:SetScript("OnEscapePressed", clear)
    box:SetScript("OnEnterPressed", function() box:ClearFocus() end)
    box:SetScript("OnEditFocusGained", function() light(true) end)
    box:SetScript("OnEditFocusLost", function() light(false) end)
    box:SetScript("OnTextChanged", function()
        local text = box:GetText() or ""
        label:SetShown(text == "")
        cross:SetShown(text ~= "")
        local entered = strtrim(text)
        if entered ~= query then
            query = entered
            onChange(entered)
        end
    end)
    return frame
end

--- Box for a level range. All are as wide as the widest range in the game's font.
---@param parent Frame|table
---@param colors table<string, GFColor>|nil
---@return table  frame with SetLevels
function Theme.Badge(parent, colors)
    colors = colors or Theme.colors
    local badge = CreateFrame("Frame", nil, parent)
    local tint = roundLabel(badge, BADGE_HEIGHT)
    badge:EnableMouse(false)
    badge.label = Theme.Text(badge, "small", colors.muted)
    badge.label:SetPoint("CENTER")
    badge.label:SetText(WIDEST_LEVELS)
    badge:SetSize(math.ceil(badge.label:GetStringWidth()) + BADGE_PADDING * 2, BADGE_HEIGHT)

    ---@param levels string|nil  hides the box without
    ---@param color GFColor|nil
    function badge:SetLevels(levels, color)
        self:SetShown(levels ~= nil)
        color = color or colors.muted
        self.label:SetText(levels or "")
        self.label:SetTextColor(unpack(color))
        tint(color)
    end
    return badge
end

-- Stands in the box of a guide whose levels nobody knows, so all names begin in one line.
Theme.NO_LEVELS = "-"

--- Splits "12-17 The Barrens" into name and levels. Without levels in the name those of its
--- quests count.
---@param name string
---@param ref GFGuideRef|nil
---@return string name
---@return number|nil low
---@return number|nil high
function Theme.GuideLevels(name, ref)
    local low, high, rest = name:match("^(%d+)%s*%-%s*(%d+)%s+(.+)$")
    if rest then
        return rest, tonumber(low), tonumber(high)
    end
    local info = ref and ns.DungeonIndex.Get(ref)
    if info and info.low then
        return name, info.low, info.high
    end
    return name, nil, nil
end

--- Name and levels of a guide, the levels coloured by how well they fit.
---@param name string
---@param ref GFGuideRef|nil
---@return string name
---@return string|nil range
---@return GFColor|nil color
function Theme.GuideName(name, ref)
    local rest, low, high = Theme.GuideLevels(name, ref)
    if not (low and high) then
        return rest, nil, nil
    end
    local level = UnitLevel("player")
    local color = Theme.fit.now
    if level > high then
        color = Theme.colors.muted
    elseif level < low then
        color = low - level <= 3 and Theme.fit.soon or Theme.fit.late
    end
    return rest, low == high and tostring(low) or low .. "-" .. high, color
end

--- Name of a guide with its levels in a box in front of it, like in the lists. The place of
--- the box counts for both.
---@param text FontString|table
---@param badge table  from Theme.Badge
---@param name string
---@param room number
---@param ref GFGuideRef|nil
---@return number width
function Theme.SetGuide(text, badge, name, room, ref)
    local rest, range, color = Theme.GuideName(name, ref)
    range = range or ref and Theme.NO_LEVELS
    badge:SetLevels(range, color)
    local taken = range and badge:GetWidth() + BADGE_GAP or 0
    text:SetPoint("LEFT", badge, "LEFT", taken, 0)
    text:SetWidth(0) -- otherwise the text would be measured cut off
    text:SetText(rest)
    text:SetWidth(math.min(room - taken, math.ceil(text:GetStringWidth()) + 1))
    return taken + text:GetWidth()
end

--- "Azshara  52" with the levels in the background.
---@param name string
---@return string
function Theme.GuideTitle(name)
    local rest, range = Theme.GuideName(name)
    return range and rest .. "  " .. Theme.InColor(range, Theme.colors.muted) or rest
end

--- Name of an own route. Those of older versions keep theirs, because RestedXP finds the
--- progress by it; only what is shown follows the new word.
---@param name string
---@return string
function Theme.RouteName(name)
    local shown = name
    for _, old in ipairs({ "Idealer Guide", "Ideal guide" }) do
        shown = shown:gsub(old .. " (%d+%-%d+)", ns.L.CATEGORY_ideal .. " %1")
    end
    return shown
end

--- Name of a guide series without what all of them have in common.
---@param name string
---@return string
function Theme.SeriesName(name)
    return (Theme.RouteName(name):gsub("^RestedXP%s+", ""))
end

---@alias GFButtonStyle "primary"|"secondary"|"off"

---@class GFButtonLook
---@field fill GFColor
---@field edge GFColor
---@field text GFColor
---@field hoverFill GFColor
---@field hoverEdge GFColor
---@field hoverText GFColor

---@type table<GFButtonStyle, GFButtonLook>
local BUTTON_LOOKS = {
    primary = {
        fill = Theme.colors.action, edge = Theme.colors.action, text = Theme.colors.bright,
        hoverFill = Theme.colors.actionHover, hoverEdge = Theme.colors.actionHover, hoverText = Theme.colors.bright,
    },
    secondary = {
        fill = Theme.colors.quiet, edge = Theme.colors.border, text = Theme.colors.text,
        hoverFill = Theme.colors.hover, hoverEdge = Theme.colors.accent, hoverText = Theme.colors.bright,
    },
    off = {
        fill = Theme.colors.track, edge = Theme.colors.track, text = Theme.colors.muted,
        hoverFill = Theme.colors.track, hoverEdge = Theme.colors.track, hoverText = Theme.colors.muted,
    },
}

--- Button with a ground. SetStyle(style, tip) changes how it looks and what the tooltip
--- says; the style "off" also blocks clicks.
---@param parent Frame|table
---@param width number
---@param onClick fun()
---@return Button|table
function Theme.Button(parent, width, onClick)
    local button = CreateFrame("Button", nil, parent)
    button:SetSize(width, BUTTON_HEIGHT)
    local size = BUTTON_HEIGHT * ROUND_SHARE
    local tintGround = Theme.Stretched(button, "BACKGROUND", "button", Theme.colors.action, size, ROUND_SHARE)
    local tintEdge = Theme.Stretched(button, "BORDER", "button-edge", Theme.colors.border, size, ROUND_SHARE)
    button.label = Theme.Text(button, "body", Theme.colors.bright)
    button.label:SetPoint("CENTER")
    ---@type GFButtonStyle, string|nil, boolean
    local style, tip, light = "primary", nil, 0

    local function paint()
        local look, Blend = BUTTON_LOOKS[style], ns.Motion.Blend
        tintGround(Blend(look.fill, look.hoverFill, light))
        tintEdge(Blend(look.edge, look.hoverEdge, light))
        button.label:SetTextColor(Blend(look.text, look.hoverText, light))
        if button.icon then
            button.icon:SetVertexColor(Blend(look.text, look.hoverText, light))
        end
    end

    ---@param isOver boolean
    local function setOver(isOver)
        local from, to = light, isOver and 1 or 0
        ns.Motion.Run(button, ns.Motion.HOVER, function(share)
            light = from + (to - from) * share
            paint()
        end)
    end

    --- Shows an icon instead of a text, which moves to the tooltip.
    ---@param icon string  Media name
    ---@param title string
    function button.SetIcon(icon, title)
        button.title = title
        button.icon = Theme.Texture(button, "ARTWORK", Theme.Media(icon), Theme.colors.bright)
        button.icon:SetSize(BUTTON_HEIGHT * 0.5, BUTTON_HEIGHT * 0.5)
        button.icon:SetPoint("CENTER")
        button:SetWidth(BUTTON_HEIGHT)
    end

    --- Changes the text and fits the width to it.
    ---@param text string
    function button.SetLabel(text)
        button.label:SetText(text)
        button.fitting = math.ceil(button.label:GetStringWidth()) + BUTTON_PADDING * 2
        button:SetWidth(button.fitting)
    end

    ---@param newStyle GFButtonStyle
    ---@param newTip string|nil
    function button.SetStyle(newStyle, newTip)
        style, tip = newStyle, newTip
        button.style = newStyle
        paint()
    end
    button.SetStyle("primary")
    button:SetScript("OnEnter", function()
        setOver(true)
        if tip then
            ns.Tip:SetOwner(button, "ANCHOR_TOP")
            ns.Tip:SetText(button.title or button.label:GetText())
            local r, g, b = unpack(Theme.colors.text)
            ns.Tip:AddLine(tip, r, g, b, true)
            ns.Tip:Show()
        end
    end)
    button:SetScript("OnLeave", function()
        setOver(false)
        ns.Tip:Hide()
    end)
    button:SetScript("OnClick", function()
        if style ~= "off" then
            onClick()
        end
    end)
    return button
end

--- Button without a frame: an icon or a short label that lights up under the mouse.
---@param parent Frame|table
---@param size number
---@param icon string|nil  Media name
---@param onClick fun()|nil
---@param onTooltip fun(tooltip: table)|nil
---@param colors table<string, GFColor>|nil
---@return Button|table
function Theme.GlyphButton(parent, size, icon, onClick, onTooltip, colors)
    colors = colors or Theme.colors
    local button = CreateFrame("Button", nil, parent)
    button:SetSize(size, size)
    button.wash = Theme.Texture(button, "BACKGROUND", Theme.Media("button"), colors.hover)
    button.wash:SetAllPoints()
    button.wash:Hide()
    if icon then
        button.icon = Theme.Texture(button, "ARTWORK", Theme.Media(icon), colors.text)
        button.icon:SetSize(size * 0.6, size * 0.6)
        button.icon:SetPoint("CENTER")
    else
        button.label = Theme.Text(button, "body", colors.text)
        button.label:SetPoint("CENTER")
    end
    button:SetScript("OnEnter", function()
        ns.Motion.Light(button.wash, true)
        if onTooltip then
            ns.Tip:SetOwner(button, "ANCHOR_TOP")
            onTooltip(ns.Tip)
            ns.Tip:Show()
        end
    end)
    button:SetScript("OnLeave", function()
        ns.Motion.Light(button.wash, false)
        ns.Tip:Hide()
    end)
    button:SetScript("OnClick", onClick)
    return button
end

--- Slider from 0 to 1.
---@param parent Frame|table
---@param width number
---@param onChange fun(value: number)  only for changes made by the player
---@return Slider|table
function Theme.Slider(parent, width, onChange)
    local slider = CreateFrame("Slider", nil, parent)
    slider:SetOrientation("HORIZONTAL")
    slider:SetSize(width, 16)
    local track = Theme.Texture(slider, "BACKGROUND", nil, Theme.colors.track)
    track:SetPoint("LEFT")
    track:SetPoint("RIGHT")
    track:SetHeight(3)
    slider:SetThumbTexture(Theme.Media("disc"))
    local thumb = slider:GetThumbTexture()
    thumb:SetSize(12, 12)
    thumb:SetVertexColor(unpack(Theme.colors.bright))
    local fill = Theme.Texture(slider, "BORDER", nil, Theme.colors.accent)
    fill:SetPoint("LEFT")
    fill:SetPoint("RIGHT", thumb, "CENTER")
    fill:SetHeight(3)
    slider:SetMinMaxValues(0, 1)
    slider:SetValue(0)
    slider:SetScript("OnValueChanged", function(_, value, isUserInput)
        if isUserInput then
            onChange(value)
        end
    end)
    return slider
end

---@class GFTabs
---@field frame Frame|table
---@field buttons table<string, Button|table>
---@field Select fun(key: string)

---@class GFTab
---@field key string
---@field text string
---@field note string|nil  tooltip
---@field icon string|nil  Media name

--- Row of text tabs, the selected one underlined.
---@param parent Frame|table
---@param height number
---@param padding number  left and right of each text
---@param tabs GFTab[]
---@param onSelect fun(key: string)
---@return GFTabs
function Theme.Tabs(parent, height, padding, tabs, onSelect)
    local frame = CreateFrame("Frame", nil, parent)
    local buttons, width = {}, 0
    for _, tab in ipairs(tabs) do
        local button = CreateFrame("Button", nil, frame)
        button.label = Theme.Text(button, "body", Theme.colors.muted)
        button.label:SetText(tab.text)
        local left = padding
        if tab.icon then
            button.icon = Theme.Texture(button, "ARTWORK", Theme.Media(tab.icon), Theme.colors.muted)
            button.icon:SetSize(TAB_ICON, TAB_ICON)
            button.icon:SetPoint("LEFT", left, 0)
            left = left + TAB_ICON + 5
        end
        button.label:SetPoint("LEFT", left, 0)
        button:SetSize(left + math.ceil(button.label:GetStringWidth()) + padding, height)
        button:SetPoint("LEFT", width, 0)
        width = width + button:GetWidth()
        button.left = width - button:GetWidth()
        button:SetScript("OnEnter", function()
            button.label:SetTextColor(unpack(Theme.colors.bright))
            if tab.note then
                ns.Tip:SetOwner(button, "ANCHOR_BOTTOM")
                ns.Tip:SetText(tab.text)
                local r, g, b = unpack(Theme.colors.text)
                ns.Tip:AddLine(tab.note, r, g, b, true)
                ns.Tip:Show()
            end
        end)
        button:SetScript("OnLeave", function()
            ns.Tip:Hide()
            button.label:SetTextColor(unpack(button.isSelected and Theme.colors.bright or Theme.colors.muted))
        end)
        button:SetScript("OnClick", function()
            ns.Settings.PlaySound("tab")
            onSelect(tab.key)
        end)
        buttons[tab.key] = button
    end
    frame:SetSize(width, height)

    local line = Theme.Texture(frame, "ARTWORK", nil, Theme.colors.accent)
    line:SetHeight(2)
    local marker = ns.Motion.NewMarker(function(left, size)
        line:SetPoint("BOTTOMLEFT", left, 0)
        line:SetWidth(size)
    end, function(isShown) line:SetShown(isShown) end)

    ---@param key string
    local function select(key)
        for tabKey, button in pairs(buttons) do
            button.isSelected = tabKey == key
            if button.isSelected then
                marker:MoveTo(button.left, button:GetWidth())
            end
            button.label:SetTextColor(unpack(button.isSelected and Theme.colors.bright or Theme.colors.muted))
            if button.icon then
                button.icon:SetVertexColor(unpack(button.isSelected and Theme.colors.accent or Theme.colors.muted))
            end
        end
    end
    return { frame = frame, buttons = buttons, Select = select }
end

--- Round sign: dark disc, coloured ring, icon.
---@param parent Frame|table
---@param frameType string|nil  "Frame" without
---@return table  frame with SetSign
function Theme.Medal(parent, frameType)
    local medal = CreateFrame(frameType or "Frame", nil, parent)
    local rim = Theme.Texture(medal, "BACKGROUND", Theme.Media("disc"), Theme.colors.shade)
    rim:SetPoint("TOPLEFT", -1.5, 1.5)
    rim:SetPoint("BOTTOMRIGHT", 1.5, -1.5)
    local disc = Theme.Texture(medal, "BORDER", Theme.Media("disc"), Theme.colors.panel)
    disc:SetAllPoints()
    medal.ring = Theme.Texture(medal, "ARTWORK", Theme.Media("ring"), Theme.colors.border)
    medal.ring:SetAllPoints()
    medal.icon = Theme.Texture(medal, "OVERLAY", nil, Theme.colors.text)
    medal.icon:SetPoint("CENTER")

    ---@param size number
    ---@param icon string
    ---@param color GFColor
    ---@param ringColor GFColor|nil
    ---@param strength number|nil  0..1, below 1 for signs in the background
    function medal:SetSign(size, icon, color, ringColor, strength)
        self:SetSize(size, size)
        self.icon:SetSize(size * 0.62, size * 0.62)
        self.icon:SetTexture(icon)
        local ring = ringColor or color
        self.icon:SetVertexColor(color[1], color[2], color[3], strength or 1)
        self.ring:SetVertexColor(ring[1], ring[2], ring[3], strength or 1)
    end
    return medal
end
