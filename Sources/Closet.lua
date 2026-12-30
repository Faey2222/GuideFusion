local _, ns = ...

-- Puts windows of other addons away. Most of them work only while their window counts as
-- shown, so it moves to an invisible, tiny parent instead of being hidden. None of the
-- other addon's settings change, and without GuideFusion everything is where it was.
---@class GFCloset
local Closet = {}
ns.Closet = Closet

local STOWED_SCALE = 0.01
---@type Frame|table|nil
local closet
---@type table<table, { parent: table, strata: string, level: number }>
local homes = {}

---@param frame Frame|table|nil
---@param isVisible boolean
function Closet.Stow(frame, isVisible)
    if type(frame) ~= "table" or not frame.SetParent then
        return
    end
    if homes[frame] and frame:GetParent() ~= closet then
        homes[frame] = nil -- the addon took it out itself, for example to use it again for a new group
    end
    if (homes[frame] == nil) == isVisible then
        return
    end
    if InCombatLockdown() and frame.IsProtected and frame:IsProtected() then
        return -- tried again after the fight
    end
    if isVisible then
        local home = homes[frame]
        homes[frame] = nil
        frame:SetParent(home.parent)
        frame:SetFrameStrata(home.strata)
        frame:SetFrameLevel(home.level)
        return
    end
    if not closet then
        closet = CreateFrame("Frame", nil, UIParent)
        closet:SetSize(1, 1)
        closet:SetPoint("BOTTOMLEFT")
        closet:SetScale(STOWED_SCALE)
        closet:SetAlpha(0)
    end
    homes[frame] = { parent = frame:GetParent(), strata = frame:GetFrameStrata(), level = frame:GetFrameLevel() }
    frame:SetParent(closet)
end
