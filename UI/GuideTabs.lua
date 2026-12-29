local _, ns = ...

local L, Theme, Tabs = ns.L, ns.Theme, ns.Tabs

-- The open guides as a narrow rail at the side of the step window, with the plus for another
-- one at its foot. It has the ground and frame of the window and seems to come out from under
-- it: the part that would lie there is cut off. The tabs stand on its left, and on its right where the screen ends. The smallest
-- view goes without, there the menu lists them.
---@class GFGuideTabs
---@field frame Frame|table|nil  cuts off what lies under the window
---@field shell Frame|table|nil  the rail itself
---@field buttons (Button|table)[]
---@field add Button|table|nil
---@field isRight boolean  on the right side of the window
local GuideTabs = { buttons = {}, isRight = false }
ns.GuideTabs = GuideTabs

local WIDTH, HEIGHT, TOP, LINE, ICON = 28, 28, 16, 2, 14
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

--- What tells a tab from the others at a glance: the level it begins with, or a sign.
---@param entry GFOpenGuide
---@return string|nil level
---@return string icon
local function signOf(entry)
    local ref = Tabs.RefOf(entry)
    if ref and ns.Routes.Of(ref) then
        return nil, "route"
    end
    local _, low = Theme.GuideLevels(entry.name, ref)
    return low and tostring(low), "book"
end

--- The side of a tab or tooltip that points away from the window.
---@return "LEFT"|"RIGHT"
local function outer()
    return GuideTabs.isRight and "RIGHT" or "LEFT"
end

---@param button Button|table
local function dress(button)
    button:SetSize(WIDTH, HEIGHT)
    button.wash = Theme.Texture(button, "BORDER", Theme.Media("fade"), Theme.guide.selected)
    button.wash:SetAllPoints()
    button.wash:Hide()
    button.icon = Theme.Texture(button, "ARTWORK", nil, Theme.guide.muted)
    button.icon:SetSize(ICON, ICON)
    button.icon:SetPoint("CENTER")
    ns.Floating.Forward(button, ns.StepWindow.frame)
end

---@param button Button|table
---@param title string
---@param hint string|nil
local function light(button, title, hint)
    ns.Motion.Light(button.wash, true)
    ns.Tip:SetOwner(button, "ANCHOR_" .. outer())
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

---@param parent Frame|table
function GuideTabs.Create(parent)
    local frame = CreateFrame("Frame", nil, parent)
    frame:SetWidth(WIDTH + MARGIN)
    frame:SetClipsChildren(true)
    local shell = CreateFrame("Frame", nil, frame, "BackdropTemplate")
    shell:SetWidth(WIDTH + UNDER)
    Theme.Panel(shell, Theme.guide.background)
    GuideTabs.frame, GuideTabs.shell, GuideTabs.buttons = frame, shell, {}
    local add = CreateFrame("Button", nil, shell)
    dress(add)
    add.rule = Theme.Rule(add, Theme.guide)
    add.rule:SetHeight(1)
    add.rule:SetPoint("TOPLEFT")
    add.rule:SetPoint("TOPRIGHT")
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
    shell.facets = Theme.Facets(shell, HEIGHT * 2, 0.08, Theme.guide)
    shell.facets:SetPoint("TOPLEFT", 1, -1)
    shell.facets:SetPoint("TOPRIGHT", -1, -1)
    Theme.Border(shell, Theme.guide)
    frame:Hide()
end

---@param index number
---@return Button|table
local function getButton(index)
    local button = GuideTabs.buttons[index]
    if button then
        return button
    end
    button = CreateFrame("Button", nil, GuideTabs.shell)
    dress(button)
    button.ground = Theme.Texture(button, "BORDER", Theme.Media("fade"), Theme.colors.selected)
    button.ground:SetAllPoints()
    button:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    button.line = Theme.Texture(button, "ARTWORK", nil, Theme.colors.accent)
    button.line:SetWidth(LINE)
    button.label = Theme.Text(button, "small", Theme.colors.muted)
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

--- Keeps the tabs on the side where the screen has room for them.
---@param isForced boolean|nil
function GuideTabs.Place(isForced)
    local frame = GuideTabs.frame
    local left = frame:GetParent():GetLeft()
    local isRight = left ~= nil and left < WIDTH + MARGIN
    if isRight == GuideTabs.isRight and not isForced then
        return
    end
    GuideTabs.isRight = isRight
    local side, inner, sign = outer(), isRight and "LEFT" or "RIGHT", isRight and 1 or -1
    frame:ClearAllPoints()
    frame:SetPoint("TOP" .. inner, frame:GetParent(), "TOP" .. side, sign * OUTSIDE, MARGIN - TOP)
    GuideTabs.shell:ClearAllPoints()
    GuideTabs.shell:SetPoint("TOP" .. side, -sign * MARGIN, -MARGIN)
    -- The light of a tab comes from the outer edge.
    local from, to = isRight and 1 or 0, isRight and 0 or 1
    for i, button in ipairs(GuideTabs.buttons) do
        button:ClearAllPoints()
        button:SetPoint("TOP" .. side, 0, -(i - 1) * HEIGHT)
        button.line:ClearAllPoints()
        button.line:SetPoint("TOP" .. side)
        button.line:SetPoint("BOTTOM" .. side)
        button.ground:SetTexCoord(from, to, 0, 1)
        button.wash:SetTexCoord(from, to, 0, 1)
    end
    GuideTabs.add:ClearAllPoints()
    GuideTabs.add:SetPoint("TOP" .. side, 0, -#Tabs.List() * HEIGHT)
    GuideTabs.add.wash:SetTexCoord(from, to, 0, 1)
end

---@param isWanted boolean
---@param alpha number
function GuideTabs.Draw(isWanted, alpha)
    local frame, shell = GuideTabs.frame, GuideTabs.shell
    local list, active = Tabs.List()
    local isShown = isWanted and #list > 0
    frame:SetShown(isShown)
    if not isShown then
        return
    end
    for i, entry in ipairs(list) do
        local button, isActive = getButton(i), i == active
        local level, icon = signOf(entry)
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
        button.label:SetText(level or "")
        button.label:SetTextColor(unpack(color))
        button.icon:SetShown(not level)
        button.icon:SetTexture(Theme.Media(icon))
        button.icon:SetVertexColor(unpack((isActive or isForeign) and colors.accent or color))
        button:Show()
    end
    for i = #list + 1, #GuideTabs.buttons do
        GuideTabs.buttons[i]:Hide()
    end
    GuideTabs.add.icon:SetAlpha(#list < Tabs.MAX and 1 or FULL)
    local color = Theme.guide.background
    shell:SetBackdropColor(color[1], color[2], color[3], color[4] * alpha)
    shell.facets:SetAlpha(alpha)
    shell:SetHeight((#list + 1) * HEIGHT)
    frame:SetHeight((#list + 1) * HEIGHT + MARGIN * 2)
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
