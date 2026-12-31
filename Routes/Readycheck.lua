local _, ns = ...

local Party = ns.Party

-- For the time being: the experience of members who have the addon Readycheck, but not a GuideFusion
-- that tells it. Readycheck writes it to the group anyway, here it is only read. Nothing is sent, and
-- without this file only these bars are missing.
---@class GFReadycheck
local Readycheck = {}
ns.Readycheck = Readycheck

local PREFIX = "FQP"
---@type table<string, boolean>  not the guild, which Readycheck writes to as well
local CHANNELS = { PARTY = true, INSTANCE_CHAT = true }

--- Whatever arrives was written by others: nothing of it is trusted.
---@param sender string
---@param message string  "X|level|xp|needed|rested|..."
function Readycheck.Receive(sender, message)
    local xp, needed, rested = message:match("^X|%d+|(%d+)|(%d+)|(%d*)")
    xp, needed = tonumber(xp), tonumber(needed)
    if not xp or not needed or needed <= 0 then
        return
    end
    local member = Party.MemberOf(sender)
    -- What GuideFusion itself tells counts, also that somebody does not want to share it.
    if not member or member.tellsExperience then
        return
    end
    local share, restedShare = math.min(1, xp / needed), math.min(9, (tonumber(rested) or 0) / needed)
    local known = member.experience
    -- Readycheck also writes when only the bags changed.
    if known and known.share == share and known.rested == restedShare then
        return
    end
    member.experience = { share = share, rested = restedShare }
    member.figures = { xp = math.min(xp, needed), needed = needed, rested = tonumber(rested) or 0, at = GetTime() }
    Party.Changed()
end

local events = CreateFrame("Frame")
events:RegisterEvent("PLAYER_LOGIN")
events:RegisterEvent("CHAT_MSG_ADDON")
events:SetScript("OnEvent", function(_, event, prefix, message, channel, sender)
    if event == "PLAYER_LOGIN" then
        C_ChatInfo.RegisterAddonMessagePrefix(PREFIX)
        return
    end
    message, sender = ns.Plain(message), ns.Plain(sender)
    if prefix == PREFIX and CHANNELS[channel] and type(message) == "string" and type(sender) == "string" then
        Readycheck.Receive(sender, message)
    end
end)
