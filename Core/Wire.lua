local _, ns = ...

-- Messages between the GuideFusion of the players in a group. Long ones go out in pieces, as
-- fast as the server allows: a few at once, then one each second.
---@class GFWire
local Wire = {}
ns.Wire = Wire

---@alias GFLane "bulk"|"quick"

-- The server counts each prefix by itself, so a long message does not hold up the short ones.
---@type table<GFLane, string>
local PREFIXES = { bulk = "GuideFusion", quick = "GuideFusionP" }
local PIECE, MAX_PIECES = 230, 160
local BURST, REFILL_SECONDS, RETRY_SECONDS, MAX_RETRIES = 8, 1.1, 2, 15
local TICK_SECONDS = 0.2
-- Pieces of a message that never came to its end are forgotten.
local FORGET_SECONDS = 180

---@class GFWireItem
---@field text string
---@field key string|nil     a newer message with the same key takes its place
---@field onSent fun()|nil

---@class GFWireLane
---@field queue GFWireItem[]
---@field room number        messages that may go out right now
---@field at number          when `room` was counted
---@field pausedTill number
---@field retries number

---@type table<GFLane, GFWireLane>
local lanes = {}
---@type table<string, fun(sender: string, text: string)>
local handlers = {}
---@type table<string, { pieces: string[], count: number, total: number, at: number }>
local open = {}
local messageNumber, isRunning = 0, false

--- Where the group talks, nil without one.
---@return string|nil
local function channel()
    if LE_PARTY_CATEGORY_INSTANCE and IsInGroup(LE_PARTY_CATEGORY_INSTANCE) then
        return "INSTANCE_CHAT"
    end
    return IsInGroup() and "PARTY" or nil
end

---@return boolean
function Wire.IsOpen()
    return channel() ~= nil
end

---@param lane GFLane
---@param text string
---@return "sent"|"later"|"failed"
local function transmit(lane, text)
    local target = channel()
    if not target then
        return "failed"
    end
    local ok, result = pcall(C_ChatInfo.SendAddonMessage, PREFIXES[lane], text, target)
    if not ok then
        return "failed"
    elseif result == nil or result == true or result == 0 then
        return "sent"
    end
    -- Anything else passes: too many messages, a loading screen, a fight in which chat is closed.
    return "later"
end

---@param name GFLane
---@param lane GFWireLane
local function work(name, lane)
    local now = GetTime()
    lane.room = math.min(BURST, lane.room + (now - lane.at) / REFILL_SECONDS)
    lane.at = now
    while lane.queue[1] and lane.room >= 1 and now >= lane.pausedTill do
        local item = lane.queue[1]
        local result = transmit(name, item.text)
        if result == "later" and lane.retries < MAX_RETRIES then
            lane.retries, lane.room, lane.pausedTill = lane.retries + 1, 0, now + RETRY_SECONDS
            return
        elseif result == "failed" or result == "later" then
            lane.queue, lane.retries = {}, 0
            return
        end
        lane.retries, lane.room = 0, lane.room - 1
        table.remove(lane.queue, 1)
        if item.onSent then
            item.onSent()
        end
    end
end

local function run()
    isRunning = false
    for name, lane in pairs(lanes) do
        work(name, lane)
        if #lane.queue > 0 and not isRunning then
            isRunning = true
            C_Timer.After(TICK_SECONDS, run)
        end
    end
end

---@param name GFLane
---@param item GFWireItem
local function push(name, item)
    lanes[name] = lanes[name] or { queue = {}, room = BURST, at = GetTime(), pausedTill = 0, retries = 0 }
    local queue = lanes[name].queue
    for i, waiting in ipairs(queue) do
        if item.key and waiting.key == item.key then
            queue[i] = item
            return
        end
    end
    queue[#queue + 1] = item
end

--- Sends a message to everyone in the group.
---@param kind string    one letter
---@param text string    without zero bytes
---@param onProgress fun(sent: number, total: number)|nil
---@return boolean  false if it is too long or there is no group
function Wire.Send(kind, text, onProgress)
    local total = math.max(1, math.ceil(#text / PIECE))
    if not channel() or total > MAX_PIECES then
        return false
    end
    messageNumber = messageNumber % 999 + 1
    -- A single short message is only worth sending in its latest state.
    local isQuick = total == 1
    local lane = isQuick and "quick" or "bulk"
    for i = 1, total do
        push(lane, {
            text = ("%s%d:%d:%d:%s"):format(kind, messageNumber, i, total, text:sub((i - 1) * PIECE + 1, i * PIECE)),
            key = isQuick and kind or nil,
            onSent = onProgress and function() onProgress(i, total) end or nil,
        })
    end
    if not isRunning then
        run()
    end
    return true
end

---@param kind string
---@param handler fun(sender: string, text: string)
function Wire.On(kind, handler)
    handlers[kind] = handler
end

--- Whatever arrives was written by others: nothing of it is trusted.
---@param sender string
---@param message string
function Wire.Receive(sender, message)
    local kind, number, piece, total, text = message:match("^(%a)(%d+):(%d+):(%d+):(.*)$")
    piece, total = tonumber(piece), tonumber(total)
    if not (kind and handlers[kind] and piece and total and piece >= 1 and piece <= total and total <= MAX_PIECES) then
        return
    end
    if total > 1 then
        local now = GetTime()
        for old, waiting in pairs(open) do
            if now - waiting.at > FORGET_SECONDS then
                open[old] = nil
            end
        end
        local key = sender .. ":" .. kind .. number
        local waiting = open[key]
        if not waiting or waiting.total ~= total then
            waiting = { pieces = {}, count = 0, total = total, at = now }
            open[key] = waiting
        end
        if not waiting.pieces[piece] then
            waiting.pieces[piece], waiting.count, waiting.at = text, waiting.count + 1, now
        end
        if waiting.count < total then
            return
        end
        open[key] = nil
        text = table.concat(waiting.pieces)
    end
    local ok, err = pcall(handlers[kind], sender, text)
    if not ok then
        geterrorhandler()(err)
    end
end

--- Text made small, and safe to send.
---@param text string
---@return string
function Wire.Pack(text)
    return C_EncodingUtil.EncodeBase64(C_EncodingUtil.CompressString(text, Enum.CompressionMethod.Zlib))
end

---@param text string
---@return string|nil
function Wire.Unpack(text)
    local ok, result = pcall(function()
        return C_EncodingUtil.DecompressString(C_EncodingUtil.DecodeBase64(text), Enum.CompressionMethod.Zlib)
    end)
    return ok and type(result) == "string" and result or nil
end

local events = CreateFrame("Frame")
events:RegisterEvent("PLAYER_LOGIN")
events:RegisterEvent("CHAT_MSG_ADDON")
events:SetScript("OnEvent", function(_, event, prefix, message, _, sender)
    if event == "PLAYER_LOGIN" then
        for _, each in pairs(PREFIXES) do
            C_ChatInfo.RegisterAddonMessagePrefix(each)
        end
        return
    end
    message, sender = ns.Plain(message), ns.Plain(sender)
    if (prefix == PREFIXES.bulk or prefix == PREFIXES.quick) and type(message) == "string" and type(sender) == "string" then
        Wire.Receive(sender, message)
    end
end)
