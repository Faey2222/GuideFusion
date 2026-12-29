local _, ns = ...

-- Short movements of the interface. They are only seen when something changes, and
-- without them everything stands at its goal at once.
---@class GFMotion
local Motion = {}
ns.Motion = Motion

-- Seconds. Longer ones would let the player wait.
Motion.HOVER, Motion.GLIDE, Motion.FADE, Motion.GROW, Motion.FLASH = 0.1, 0.18, 0.16, 0.4, 0.7

---@class GFMovement
---@field age number
---@field seconds number
---@field apply fun(share: number)  0..1, slower towards the end
---@field done fun()|nil

---@type table<any, GFMovement>
local running = {}
---@type table<any, number>  how far the mouse has lit something, 0..1
local lit = setmetatable({}, { __mode = "k" })
local driver = CreateFrame("Frame")
driver:Hide()

---@param elapsed number
function Motion.Update(elapsed)
    ---@type table<any, GFMovement>
    local due = {}
    for key, movement in pairs(running) do
        due[key] = movement
    end
    for key, movement in pairs(due) do
        -- An earlier one may have replaced or stopped it.
        if running[key] == movement then
            movement.age = movement.age + elapsed
            local rest = 1 - math.min(1, movement.age / movement.seconds)
            if rest == 0 then
                running[key] = nil
            end
            movement.apply(1 - rest * rest * rest)
            if rest == 0 and movement.done then
                movement.done()
            end
        end
    end
    driver:SetShown(next(running) ~= nil)
end
driver:SetScript("OnUpdate", function(_, elapsed) Motion.Update(elapsed) end)

--- Starts a movement. A new one with the same key takes the place of the old one.
---@param key any
---@param seconds number
---@param apply fun(share: number)
---@param done fun()|nil
function Motion.Run(key, seconds, apply, done)
    running[key] = nil
    if not ns.Settings.Get("motion") then
        apply(1)
        if done then
            done()
        end
        return
    end
    running[key] = { age = 0, seconds = seconds, apply = apply, done = done }
    apply(0)
    driver:Show()
end

--- Forgets a movement, everything stays where it is.
---@param key any
function Motion.Stop(key)
    running[key] = nil
end

---@param key any
---@return boolean
function Motion.IsRunning(key)
    return running[key] ~= nil
end

---@param region Region|table
---@param from number
---@param to number
---@param seconds number|nil
---@param done fun()|nil
function Motion.Fade(region, from, to, seconds, done)
    Motion.Run(region, seconds or Motion.FADE, function(share)
        region:SetAlpha(from + (to - from) * share)
    end, done)
end

--- Light under the mouse that comes and goes softly.
---@param texture Texture|table
---@param isOver boolean
function Motion.Light(texture, isOver)
    local from, to = lit[texture] or 0, isOver and 1 or 0
    if from == to then
        texture:SetShown(isOver)
        return
    end
    texture:Show()
    Motion.Run(texture, Motion.HOVER, function(share)
        lit[texture] = from + (to - from) * share
        texture:SetAlpha(lit[texture] * (texture.strength or 1))
    end, function() texture:SetShown(isOver) end)
end

--- Switches a light at once, because its row shows something else now.
---@param texture Texture|table
---@param isLit boolean
function Motion.SetLight(texture, isLit)
    Motion.Stop(texture)
    lit[texture] = isLit and 1 or 0
    texture:SetAlpha(texture.strength or 1)
    texture:SetShown(isLit)
end

--- Lights something up for a moment.
---@param texture Texture|table
---@param strength number  0..1
function Motion.Flash(texture, strength)
    if not ns.Settings.Get("motion") then
        return
    end
    texture:Show()
    Motion.Fade(texture, strength, 0, Motion.FLASH, function() texture:Hide() end)
end

---@param from GFColor
---@param to GFColor
---@param share number
---@return number r, number g, number b, number a
function Motion.Blend(from, to, share)
    local alphaFrom, alphaTo = from[4] or 1, to[4] or 1
    return from[1] + (to[1] - from[1]) * share, from[2] + (to[2] - from[2]) * share,
        from[3] + (to[3] - from[3]) * share, alphaFrom + (alphaTo - alphaFrom) * share
end

--- Marks the selected one of several places and glides from one to the next.
---@class GFMarker
---@field at number|nil  where it stands or is going to
local Marker = {}
Marker.__index = Marker

---@param place fun(at: number, size: number)
---@param show fun(isShown: boolean)
---@return GFMarker
function Motion.NewMarker(place, show)
    return setmetatable({ place = place, show = show }, Marker)
end

---@param at number|nil     nil hides it
---@param size number|nil
---@param isStill boolean|nil  it does not glide, because everything around it moved
function Marker:MoveTo(at, size, isStill)
    size = size or 0
    if not at then
        Motion.Stop(self)
        self.at = nil
        self.show(false)
        return
    end
    if at == self.at and size == self.size then
        return
    end
    local fromAt, fromSize = self.nowAt, self.nowSize
    local glides = self.at ~= nil and not isStill
    self.at, self.size = at, size
    self.show(true)
    ---@param share number
    local function apply(share)
        self.nowAt = glides and fromAt + (at - fromAt) * share or at
        self.nowSize = glides and fromSize + (size - fromSize) * share or size
        self.place(self.nowAt, self.nowSize)
    end
    if glides then
        Motion.Run(self, Motion.GLIDE, apply)
    else
        Motion.Stop(self)
        apply(1)
    end
end
