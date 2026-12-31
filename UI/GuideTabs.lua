local _, ns = ...

local L, Theme, Tabs = ns.L, ns.Theme, ns.Tabs

-- The open guides as a narrow rail at the side of the step window, with the plus for another
-- one at its foot. It has the ground and frame of the window and seems to come out from under
-- it: the part that would lie there is cut off. The tabs stand on its left, and on its right where
-- the screen ends. The smallest view is too low for that: there they lie flat on top of the window,
-- or below it where the screen ends, and only if there is more than one. The menu of that view
-- stands on the same edge, at the right.
---@class GFGuideTabs
---@field frame Frame|table|nil  cuts off what lies under the window
---@field shell Frame|table|nil  the rail itself
---@field buttons (Button|table)[]
---@field add Button|table|nil
---@field menu Frame|table|nil  rail with the menu button of the smallest view
---@field flatWidth number  of a tab that lies flat
---@field side "LEFT"|"RIGHT"|"TOP"|"BOTTOM"  of the window
---@field isFlat boolean  side by side
local GuideTabs = { buttons = {}, side = "LEFT", isFlat = false, flatWidth = 32 }
ns.GuideTabs = GuideTabs

local WIDTH, HEIGHT, TOP, LINE, ICON = 28, 28, 16, 2, 14
-- Tabs that lie flat and are narrower than this need smaller letters.
local CROWDED = 26
local FLAT_WIDTH, FLAT_HEIGHT, FLAT_GAP = 32, 22, 8
-- The line of the window's frame is drawn this far outside of it. The rail has the same frame,
-- which needs some room, and goes on under the window so that its inner edge is not seen.
local OUTSIDE, MARGIN, UNDER = 2, 8, 20
local FULL = 0.4

---@param entry GFOpenGuide
---@return string
local function titleOf(entry)
    local ref = Tabs.RefOf(entry)
    local route = ref and ns.Routes.Of(ref)
    if route then
        return Theme.RouteName(route.name)
    end
    local name, range = Theme.GuideName(entry.name, ref)
    return range and range .. "  " .. name or name
end

---@param index number
local function close(index)
    Tabs.Report(Tabs.Close(index))
    ns.StepWindow.Read()
end

--- What tells the tabs apart at a glance: the zone in three letters. The levels are in the tooltip.
---@param list GFOpenGuide[]
---@return string[]
local function labelsOf(list)
    local names = {}
    for i, entry in ipairs(list) do
        local ref = Tabs.RefOf(entry)
        local route = ref and ns.Routes.Of(ref)
        names[i] = Theme.GuideLevels(route and Theme.RouteName(route.name) or entry.name)
    end
    return ns.TabLabels.Of(names)
end

--- Where the screen has room for what lies flat on a window.
---@param window Frame|table
---@return "TOP"|"BOTTOM"
local function flatSide(window)
    local top = window:GetTop()
    local screen = UIParent:GetHeight() * UIParent:GetEffectiveScale() / window:GetEffectiveScale()
    return top and top + FLAT_HEIGHT + MARGIN > screen and "BOTTOM" or "TOP"
end

--- Where the screen has room for the tabs.
---@return "LEFT"|"RIGHT"|"TOP"|"BOTTOM"
local function freeSide()
    local window = GuideTabs.frame:GetParent()
    if GuideTabs.isFlat then
        return flatSide(window)
    end
    local left = window:GetLeft()
    return left and left < WIDTH + MARGIN and "RIGHT" or "LEFT"
end

--- Lets the light of a tab come from the outer edge. The picture has it on its left.
---@param texture Texture|table
---@param side "LEFT"|"RIGHT"|"TOP"|"BOTTOM"
local function turnLight(texture, side)
    if side == "TOP" then
        texture:SetTexCoord(0, 0, 1, 0, 0, 1, 1, 1)
    elseif side == "BOTTOM" then
        texture:SetTexCoord(1, 0, 0, 0, 1, 1, 0, 1)
    elseif side == "RIGHT" then
        texture:SetTexCoord(1, 0, 0, 1)
    else
        texture:SetTexCoord(0, 1, 0, 1)
    end
end

--- How far the tabs rise above the window.
---@return number
function GuideTabs.Above()
    local menu = GuideTabs.menu
    return menu and menu:IsShown() and GuideTabs.side == "TOP" and FLAT_HEIGHT or 0
end

---@param button Button|table
---@param colors table<string, GFColor>
---@param window Frame|table  is dragged with it
local function dress(button, colors, window)
    button:SetSize(WIDTH, HEIGHT)
    button.wash = Theme.Texture(button, "BORDER", Theme.Media("fade"), colors.selected)
    button.wash:SetAllPoints()
    button.wash:Hide()
    button.icon = Theme.Texture(button, "ARTWORK", nil, colors.muted)
    button.icon:SetSize(ICON, ICON)
    button.icon:SetPoint("CENTER")
    ns.Floating.Forward(button, window)
end

---@param button Button|table
---@param title string
---@param hint string|nil
local function light(button, title, hint)
    ns.Motion.Light(button.wash, true)
    ns.Tip:SetOwner(button, "ANCHOR_" .. GuideTabs.side)
    ns.Tip:AddLine(title, unpack(Theme.guide.bright))
    if hint then
        ns.Tip:AddLine(hint, unpack(Theme.guide.muted))
    end
    ns.Tip:Show()
end

---@param button Button|table
local function unlight(button)
    ns.Motion.Light(button.wash, false)
    ns.Tip:Hide()
end

--- Ground and frame of a rail, inside of what cuts it off at the window.
---@param parent Frame|table
---@param colors table<string, GFColor>
---@return Frame|table frame
---@return Frame|table shell
local function newRail(parent, colors)
    local frame = CreateFrame("Frame", nil, parent)
    frame:SetClipsChildren(true)
    local shell = CreateFrame("Frame", nil, frame, "BackdropTemplate")
    Theme.Panel(shell, colors.background)
    shell.facets = Theme.Facets(shell, HEIGHT * 2, 0.08, colors)
    shell.facets:SetPoint("TOPLEFT", 1, -1)
    shell.facets:SetPoint("TOPRIGHT", -1, -1)
    Theme.Border(shell, colors)
    frame:Hide()
    return frame, shell
end

--- Lets a rail lie on the upper or lower edge of the window.
---@param frame Frame|table
---@param shell Frame|table
---@param corner "LEFT"|"RIGHT"
---@param side "TOP"|"BOTTOM"
local function layFlat(frame, shell, corner, side)
    local isTop, inwards = side == "TOP", corner == "LEFT" and 1 or -1
    local sign = isTop and 1 or -1
    frame:ClearAllPoints()
    shell:ClearAllPoints()
    frame:SetPoint((isTop and "BOTTOM" or "TOP") .. corner, frame:GetParent(), side .. corner, inwards * (TOP - MARGIN), sign * OUTSIDE)
    shell:SetPoint(side .. corner, inwards * MARGIN, -sign * MARGIN)
end

--- The menu of a window without a header, as a tab that lies flat on its edge.
---@param window Frame|table
---@param colors table<string, GFColor>
---@param onClick fun()
---@return Frame|table menu  with Place(isForced), which keeps it where the screen has room
function GuideTabs.NewMenu(window, colors, onClick)
    local menu, shell = newRail(window, colors)
    local button = CreateFrame("Button", nil, shell)
    dress(button, colors, window)
    button.icon:SetTexture(Theme.Media("more"))
    button:SetScript("OnEnter", function()
        ns.Motion.Light(button.wash, true)
        ns.Tip:SetOwner(button, "ANCHOR_" .. menu.side)
        ns.Tip:AddLine(L.MENU, unpack(colors.bright))
        ns.Tip:Show()
    end)
    button:SetScript("OnLeave", function()
        ns.Motion.Light(button.wash, false)
        ns.Tip:Hide()
    end)
    button:SetScript("OnClick", function() onClick() end)
    menu.shell, menu.button = shell, button
    menu:SetSize(FLAT_WIDTH + MARGIN * 2, FLAT_HEIGHT + MARGIN)
    shell:SetSize(FLAT_WIDTH, FLAT_HEIGHT + UNDER)
    shell.facets:SetHeight(FLAT_HEIGHT + UNDER - 2)
    button:SetSize(FLAT_WIDTH, FLAT_HEIGHT)
    ---@param isForced boolean|nil
    function menu:Place(isForced)
        local side = flatSide(window)
        if side == self.side and not isForced then
            return
        end
        self.side = side
        layFlat(self, shell, "RIGHT", side)
        button:ClearAllPoints()
        button:SetPoint(side)
        turnLight(button.wash, side)
    end
    menu:Place(true)
    return menu
end

---@param parent Frame|table
function GuideTabs.Create(parent)
    local frame, shell = newRail(parent, Theme.guide)
    GuideTabs.frame, GuideTabs.shell, GuideTabs.buttons = frame, shell, {}
    local add = CreateFrame("Button", nil, shell)
    dress(add, Theme.guide, parent)
    add.rule = Theme.Rule(add, Theme.guide)
    add.icon:SetTexture(Theme.Media("plus"))
    add:SetScript("OnEnter", function()
        light(add, #Tabs.List() >= Tabs.MAX and L.TAB_FULL:format(Tabs.MAX) or L.TAB_NEW)
    end)
    add:SetScript("OnLeave", function() unlight(add) end)
    add:SetScript("OnClick", function()
        if #Tabs.List() < Tabs.MAX then
            ns.GuideMenu.Show(true)
        end
    end)
    GuideTabs.add = add
    GuideTabs.menu = GuideTabs.NewMenu(parent, Theme.guide, function() ns.StepWindow.ShowMenu() end)
end

---@param index number
---@return Button|table
local function getButton(index)
    local button = GuideTabs.buttons[index]
    if button then
        return button
    end
    button = CreateFrame("Button", nil, GuideTabs.shell)
    dress(button, Theme.guide, ns.StepWindow.frame)
    button.ground = Theme.Texture(button, "BORDER", Theme.Media("fade"), Theme.colors.selected)
    button.ground:SetAllPoints()
    button:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    button.line = Theme.Texture(button, "ARTWORK", nil, Theme.colors.accent)
    button.line:SetWidth(LINE)
    button.icon:Hide()
    button.label = Theme.Text(button, "tab", Theme.colors.muted)
    button.label:SetPoint("CENTER")
    button:SetScript("OnEnter", function()
        light(button, button.title, #Tabs.List() > 1 and L.TAB_HINT or nil)
    end)
    button:SetScript("OnLeave", function() unlight(button) end)
    button:SetScript("OnClick", function(_, mouse)
        if mouse == "RightButton" then
            close(button.index)
        elseif button.index ~= select(2, Tabs.List()) then
            Tabs.Report(Tabs.Select(button.index))
            ns.StepWindow.Read()
        end
    end)
    GuideTabs.buttons[index] = button
    return button
end

---@return string  changes whenever the tabs do
function GuideTabs.Signature()
    local list, active = Tabs.List()
    local parts = { tostring(active) }
    for _, entry in ipairs(list) do
        parts[#parts + 1] = entry.id
    end
    return table.concat(parts, "|")
end

--- Makes the ground of a rail as see-through as that of the window.
---@param shell Frame|table
---@param alpha number
local function applyAlpha(shell, alpha)
    local color = Theme.guide.background
    shell:SetBackdropColor(color[1], color[2], color[3], color[4] * alpha)
    shell.facets:SetAlpha(alpha)
end

--- Puts one tab at its place in the rail.
---@param button Button|table
---@param index number
local function placeTab(button, index)
    local side, isFlat = GuideTabs.side, GuideTabs.isFlat
    button:SetSize(isFlat and GuideTabs.flatWidth or WIDTH, isFlat and FLAT_HEIGHT or HEIGHT)
    button:ClearAllPoints()
    if isFlat then
        button:SetPoint(side .. "LEFT", (index - 1) * GuideTabs.flatWidth, 0)
    else
        button:SetPoint("TOP" .. side, 0, -(index - 1) * HEIGHT)
    end
    turnLight(button.wash, side)
end

--- Keeps the tabs on the side where the screen has room for them.
---@param isForced boolean|nil
function GuideTabs.Place(isForced)
    local frame, shell, side = GuideTabs.frame, GuideTabs.shell, freeSide()
    if side == GuideTabs.side and not isForced then
        return
    end
    GuideTabs.side = side
    local window, isFlat = frame:GetParent(), GuideTabs.isFlat
    if isFlat then
        layFlat(frame, shell, "LEFT", side --[[@as "TOP"|"BOTTOM"]])
        GuideTabs.menu:Place(isForced)
    else
        frame:ClearAllPoints()
        shell:ClearAllPoints()
        local sign = side == "RIGHT" and 1 or -1
        frame:SetPoint(side == "RIGHT" and "TOPLEFT" or "TOPRIGHT", window, "TOP" .. side, sign * OUTSIDE, MARGIN - TOP)
        shell:SetPoint("TOP" .. side, -sign * MARGIN, -MARGIN)
    end
    for i, button in ipairs(GuideTabs.buttons) do
        placeTab(button, i)
        turnLight(button.ground, side)
        -- In the middle of what the line leaves free.
        button.label:ClearAllPoints()
        button.label:SetPoint("CENTER", isFlat and 0 or side == "RIGHT" and -LINE / 2 or LINE / 2, 0)
        button.line:ClearAllPoints()
        button.line:SetSize(LINE, LINE)
        button.line:SetPoint(isFlat and side .. "LEFT" or "TOP" .. side)
        button.line:SetPoint(isFlat and side .. "RIGHT" or "BOTTOM" .. side)
    end
    local add = GuideTabs.add
    placeTab(add, #Tabs.List() + 1)
    add.rule:ClearAllPoints()
    add.rule:SetSize(1, 1)
    add.rule:SetPoint("TOPLEFT")
    add.rule:SetPoint(isFlat and "BOTTOMLEFT" or "TOPRIGHT")
end

---@param isWanted boolean
---@param alpha number
---@param isFlat boolean|nil  for the smallest view
function GuideTabs.Draw(isWanted, alpha, isFlat)
    local frame, shell = GuideTabs.frame, GuideTabs.shell
    local list, active = Tabs.List()
    local isShown = isWanted and #list > (isFlat and 1 or 0)
    GuideTabs.isFlat = isFlat == true
    frame:SetShown(isShown)
    local menu, room = GuideTabs.menu, FLAT_HEIGHT + UNDER
    menu:SetShown(isWanted and GuideTabs.isFlat)
    if menu:IsShown() then
        applyAlpha(menu.shell, alpha)
        -- In a narrow window the tabs move closer together.
        local free = frame:GetParent():GetWidth() - TOP * 2 - FLAT_WIDTH - FLAT_GAP
        GuideTabs.flatWidth = math.min(FLAT_WIDTH, math.floor(free / (#list + 1)))
    end
    if not isShown then
        if menu:IsShown() then
            GuideTabs.Place(true)
        end
        return
    end
    local labels = labelsOf(list)
    for i, entry in ipairs(list) do
        local button, isActive, label = getButton(i), i == active, labels[i]
        -- The sign of a guide from another addon stays bronze while another one is active. Levels
        -- have the tone of the window, so nothing bluish is left on a bronze ground.
        local isForeign = ns.Routes.IsForeign(Tabs.RefOf(entry))
        local colors = isForeign and Theme.bronze or Theme.colors
        local color = isActive and colors.bright or Theme.guide.muted
        button.index, button.title = i, titleOf(entry)
        button.ground:SetShown(isActive)
        button.line:SetShown(isActive)
        button.ground:SetVertexColor(unpack(colors.selected))
        button.line:SetVertexColor(unpack(colors.accent))
        Theme.StyleText(button.label, GuideTabs.isFlat and GuideTabs.flatWidth < CROWDED and "tiny" or "tab",
            not isActive and isForeign and colors.accent or color)
        button.label:SetText(label)
        button:Show()
    end
    for i = #list + 1, #GuideTabs.buttons do
        GuideTabs.buttons[i]:Hide()
    end
    GuideTabs.add.icon:SetAlpha(#list < Tabs.MAX and 1 or FULL)
    applyAlpha(shell, alpha)
    local count = #list + 1
    if isFlat then
        shell:SetSize(count * GuideTabs.flatWidth, room)
        frame:SetSize(count * GuideTabs.flatWidth + MARGIN * 2, FLAT_HEIGHT + MARGIN)
    else
        shell:SetSize(WIDTH + UNDER, count * HEIGHT)
        frame:SetSize(WIDTH + MARGIN, count * HEIGHT + MARGIN * 2)
    end
    shell.facets:SetHeight(isFlat and room - 2 or HEIGHT * 2)
    GuideTabs.Place(true)
end

--- The open guides as rows of a menu.
---@return GFMenuRow[]
function GuideTabs.Rows()
    local list, active = Tabs.List()
    ---@type GFMenuRow[]
    local rows = {}
    for i, entry in ipairs(#list > 1 and list or {}) do
        rows[#rows + 1] = {
            text = titleOf(entry), color = i == active and Theme.colors.accent or nil,
            onClick = function() Tabs.Report(Tabs.Select(i)) end,
        }
    end
    if #rows > 0 then
        rows[#rows + 1] = { isRule = true }
        rows[#rows + 1] = { text = L.TAB_CLOSE, icon = "close", onClick = function() close(active) end }
    end
    rows[#rows + 1] = { text = L.TAB_NEW, icon = "plus", submenu = function() return ns.GuideMenu.Rows(true) end }
    return rows
end
