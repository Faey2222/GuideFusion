local _, ns = ...

local L, Theme, Settings = ns.L, ns.Theme, ns.Settings

-- GuideFusion's emblem at the edge of the minimap. Can be dragged around it.
---@class GFMinimapButton
---@field frame Button|table|nil
local MinimapButton = {}
ns.MinimapButton = MinimapButton

local SIZE, OUTSIDE = 31, 5
-- The game's own round border. Its picture differs between the clients, the newer one is centered.
local BORDER = "Interface\\Minimap\\MiniMap-TrackingBorder"
local LIGHT = "Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight"
local DISC_SIZE = 24
local DEFAULT_ANGLE = 215 -- degrees, counterclockwise from the right

local function place()
    local angle = math.rad(tonumber(GuideFusionDB.minimapAngle) or DEFAULT_ANGLE)
    local x, y = math.cos(angle), math.sin(angle)
    local half = Minimap:GetWidth() / 2 + OUTSIDE
    if GetMinimapShape and GetMinimapShape() == "SQUARE" then
        half = half / math.max(math.abs(x), math.abs(y))
    end
    MinimapButton.frame:ClearAllPoints()
    MinimapButton.frame:SetPoint("CENTER", Minimap, "CENTER", x * half, y * half)
end

local function followMouse()
    local centerX, centerY = Minimap:GetCenter()
    local x, y = GetCursorPosition()
    local scale = Minimap:GetEffectiveScale()
    if centerX and centerY then
        GuideFusionDB.minimapAngle = math.deg(math.atan2(y / scale - centerY, x / scale - centerX))
        place()
    end
end

function MinimapButton.Refresh()
    if MinimapButton.frame then
        MinimapButton.frame:SetShown(Settings.Get("minimapButton"))
        place()
    end
end

function MinimapButton.Create()
    if not Minimap or MinimapButton.frame then
        return
    end
    local button = CreateFrame("Button", "GuideFusionMinimapButton", Minimap)
    MinimapButton.frame = button
    button:SetSize(SIZE, SIZE)
    button:SetFrameStrata("MEDIUM")
    button:SetFrameLevel(Minimap:GetFrameLevel() + 8)
    button.icon = Theme.Texture(button, "ARTWORK", Theme.Media("emblem-round"), Theme.colors.bright)
    button.border = Theme.Texture(button, "OVERLAY", BORDER, Theme.colors.bright)
    button.border:SetPoint("TOPLEFT")
    if AddonCompartmentFrame then
        button.icon:SetSize(DISC_SIZE, DISC_SIZE)
        button.icon:SetPoint("CENTER")
        button.border:SetSize(50, 50)
    else
        button.icon:SetSize(DISC_SIZE - 2, DISC_SIZE - 2)
        button.icon:SetPoint("CENTER", button, "TOPLEFT", 17, -15)
        button.border:SetSize(53, 53)
    end
    button.light = Theme.Texture(button, "HIGHLIGHT", LIGHT, Theme.colors.bright)
    button.light:SetAllPoints()
    button.light:SetBlendMode("ADD")
    button:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    button:RegisterForDrag("LeftButton")
    button:SetScript("OnClick", function(_, mouseButton)
        if mouseButton == "RightButton" then
            ns.GuideMenu.Show()
        else
            ns.MainWindow:Toggle()
        end
    end)
    button:SetScript("OnDragStart", function()
        ns.Tip:Hide()
        button:SetScript("OnUpdate", followMouse)
    end)
    button:SetScript("OnDragStop", function() button:SetScript("OnUpdate", nil) end)
    button:SetScript("OnEnter", function()
        ns.Tip:SetOwner(button, "ANCHOR_LEFT")
        ns.Tip:SetText("GuideFusion")
        local r, g, b = unpack(Theme.colors.text)
        ns.Tip:AddLine(L.MINIMAP_HINT, r, g, b)
        ns.Tip:AddLine(L.VERSION:format(ns.VERSION), unpack(Theme.colors.muted))
        ns.Tip:Show()
    end)
    button:SetScript("OnLeave", function() ns.Tip:Hide() end)
    MinimapButton.Refresh()
end
Settings.OnChange(MinimapButton.Refresh)
