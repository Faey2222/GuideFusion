local _, ns = ...

local Settings = ns.Settings

-- Small frames that stand on the screen by themselves: arrow, step window and so on. They can be
-- dragged, remember their place and disappear in combat if wanted.
---@class GFFloating
local Floating = {}
ns.Floating = Floating

--- Anchors a frame of changing height at the edge that has to stay where it is.
---@param frame Frame|table
local function holdEdge(frame)
    if not (frame.growsDown or frame.growsUp) then
        return
    end
    local left, edge = frame:GetLeft(), frame.growsUp and frame:GetBottom() or not frame.growsUp and frame:GetTop()
    if left and edge then
        frame:ClearAllPoints()
        frame:SetPoint(frame.growsUp and "BOTTOMLEFT" or "TOPLEFT", UIParent, "BOTTOMLEFT", left, edge)
    end
end

--- Frames with action buttons belong to the client while the character fights.
---@param frame Frame|table
---@return boolean
local function isLocked(frame)
    return InCombatLockdown() and frame:IsProtected() and true or false
end

---@param frame Frame|table
---@param key string
local function store(frame, key)
    holdEdge(frame)
    local point, _, relative, x, y = frame:GetPoint()
    GuideFusionDB.floating = GuideFusionDB.floating or {}
    GuideFusionDB.floating[key] = { point, relative, x, y }
end

--- Puts a frame at its stored place, or at the given one.
---@param frame Frame|table
---@param key string
---@param default { [1]: string, [2]: number, [3]: number }  point, x, y
local function restore(frame, key, default)
    local place = GuideFusionDB.floating and GuideFusionDB.floating[key]
    frame:ClearAllPoints()
    if place then
        frame:SetPoint(place[1], UIParent, place[2], place[3], place[4])
    else
        frame:SetPoint(default[1], UIParent, default[1], default[2], default[3])
    end
    holdEdge(frame)
end

--- Whether the player has put the frame somewhere.
---@param frame Frame|table
---@return boolean
function Floating.HasPlace(frame)
    return GuideFusionDB.floating ~= nil and GuideFusionDB.floating[frame.placeKey] ~= nil
end

--- Holds the edge that stays where it is. A frame that sits on another one until it is dragged away gets no place of
--- its own by that.
---@param frame Frame|table
local function settle(frame)
    if frame.docks and not Floating.HasPlace(frame) then
        frame.dockX = nil
        holdEdge(frame)
    else
        store(frame, frame.placeKey)
    end
end

--- Ends dragging and remembers the place.
---@param frame Frame|table
function Floating.Drop(frame)
    if frame.isMoving then
        frame.isMoving = false
        frame:StopMovingOrSizing()
        store(frame, frame.placeKey)
    end
end

---@param frame Frame|table
---@return boolean
local function isPinned(frame)
    local key = frame.placeKey .. "Lock"
    return Settings.Has(key) and Settings.Get(key) or isLocked(frame)
end

--- Lets a frame be dragged by one of its parts that needs the mouse itself.
---@param part Frame|table
---@param frame Frame|table
function Floating.Forward(part, frame)
    part:EnableMouse(true)
    part:RegisterForDrag("LeftButton")
    part:SetScript("OnDragStart", function()
        if not isPinned(frame) then
            frame.isMoving = true
            frame:StartMoving()
        end
    end)
    part:SetScript("OnDragStop", function() Floating.Drop(frame) end)
end

---@param frame Frame|table
---@param key "arrow"|"tracker"|"buttons"|"useButtons"|"party"|"itemPopup"|"offer"|"toast"  settings, if there are any: <key>Lock, <key>Size
---@param default { [1]: string, [2]: number, [3]: number }
function Floating.Attach(frame, key, default)
    frame:SetMovable(true)
    frame:SetClampedToScreen(true)
    frame.placeKey, frame.placeDefault = key, default
    Floating.Forward(frame, frame)
    restore(frame, key, default)
end

--- Lets a frame of changing height grow upwards, its lower edge then stays where it is.
---@param frame Frame|table
---@param isUp boolean
function Floating.SetGrowth(frame, isUp)
    if (frame.growsUp or false) ~= isUp then
        frame.growsUp = isUp
        settle(frame)
    end
end

--- Applies the size and keeps the frame where it is.
---@param frame Frame|table
function Floating.Scale(frame)
    local scale = Settings.Get(frame.placeKey .. "Size") / 100
    local old = frame:GetScale()
    if math.abs(old - scale) < 0.001 then
        return
    end
    local point, relativeTo, relative, x, y = frame:GetPoint()
    frame:SetScale(scale)
    -- Offsets count in the frame's own scale.
    frame:SetPoint(point, relativeTo, relative, x * old / scale, y * old / scale)
    if GuideFusionDB.floating and GuideFusionDB.floating[frame.placeKey] then
        store(frame, frame.placeKey)
    end
end

--- Forgets the stored place.
---@param frame Frame|table
function Floating.Reset(frame)
    if GuideFusionDB.floating then
        GuideFusionDB.floating[frame.placeKey] = nil
    end
    if isLocked(frame) then
        return
    end
    frame.dockX = nil
    restore(frame, frame.placeKey, frame.placeDefault)
    if frame.growsUp then
        settle(frame) -- the default place is one for the upper edge
    end
end
