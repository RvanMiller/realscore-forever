-- RealScore: sharing scores between RealScore users over the hidden addon
-- message channel, so their tooltips can show each other's scores without
-- an inspect (out of range, in combat, or when inspects are slow).
--
-- Each copy sends its own score to its group and guild: at login, when its
-- score changes, and when the group grows (so newcomers hear everyone).
-- Message: "1:<CLASS>:<tree 0-3>:<RealScore or ->:<GearScore>:<milestone stars or ->"
-- (the stars field was added later; messages without it are still read)
--
-- Shared scores are what the other player's addon reports, so they can't be
-- verified: tooltips label them "shared", and a score from an inspect always
-- takes their place.
local _, ns = ...

local PREFIX = "RealScore"
local PROTOCOL = "1"
local SEND_THROTTLE = 15 -- seconds between messages on one channel
local MAX_SCORE = 99999
local MAX_STARS = 20     -- sanity limit; newer versions may have more milestones than this one

-- Received scores this session: [name key] = { realScore, gearScore, stars, class, tree, specName, time }
ns.sharedScores = {}

local lastSent = {}      -- [channel] = GetTime()
local sendScheduled = {} -- [channel] = true while a delayed send is waiting
local lastGroupSize = 0

local function Enabled()
    return ns.db and ns.db.shareScores
end

local function OwnMessage()
    local result = ns.playerResult
    if not (result and result.spec and result.spec.class) then return nil end
    local realScore = result.score and tostring(result.score.total) or "-"
    local stars = result.rank and tostring(result.rank.stars) or "-"
    return table.concat({ PROTOCOL, result.spec.class, result.spec.tree or 0, realScore, result.gearScore, stars }, ":")
end

local function SendNow(channel)
    sendScheduled[channel] = nil
    local message = Enabled() and OwnMessage()
    if not message then return end
    lastSent[channel] = GetTime()
    local send = (C_ChatInfo and C_ChatInfo.SendAddonMessage) or SendAddonMessage
    ns.Call(send, PREFIX, message, channel)
end

-- Sends now, or once the channel's throttle has passed (latest score wins).
local function Send(channel)
    if sendScheduled[channel] then return end
    local wait = SEND_THROTTLE - (GetTime() - (lastSent[channel] or -SEND_THROTTLE))
    if wait <= 0 then
        SendNow(channel)
    else
        sendScheduled[channel] = true
        C_Timer.After(wait, function() SendNow(channel) end)
    end
end

local function Broadcast()
    if not Enabled() then return end
    if IsInGuild and IsInGuild() then Send("GUILD") end
    if not IsInGroup then return end
    if LE_PARTY_CATEGORY_INSTANCE and IsInGroup(LE_PARTY_CATEGORY_INSTANCE) then
        Send("INSTANCE_CHAT")
    end
    if IsInRaid and IsInRaid(LE_PARTY_CATEGORY_HOME) then
        Send("RAID")
    elseif IsInGroup(LE_PARTY_CATEGORY_HOME) then
        Send("PARTY")
    end
end

-- Parses a message strictly; anything malformed is ignored.
local function Parse(text)
    if type(text) ~= "string" or #text > 64 then return nil end
    local protocol, class, tree, realScore, gearScore, stars =
        text:match("^(%d+):(%u+):(%d):([%d%-]+):(%d+):?([%d%-]*)$")
    if protocol ~= PROTOCOL or not ns.TREE_NAMES[class] then return nil end
    tree = tonumber(tree)
    gearScore = tonumber(gearScore)
    realScore = realScore ~= "-" and tonumber(realScore) or nil
    stars = tonumber(stars) -- nil for "-" or a message without the field
    if tree > 3 or gearScore > MAX_SCORE or (realScore and realScore > MAX_SCORE) then return nil end
    if stars and stars > MAX_STARS then return nil end
    return class, tree, realScore, gearScore, stars
end

local function OnAddonMessage(prefix, text, _, sender)
    if prefix ~= PREFIX or not Enabled() then return end
    if type(sender) ~= "string" or ns.IsSecret(sender) or ns.IsSecret(text) then return end
    local key = Ambiguate and Ambiguate(sender, "none") or sender
    if key == ns.UnitNameKey("player") then return end -- our own message

    local class, tree, realScore, gearScore, stars = Parse(text)
    if not class then return end
    local specName
    if tree > 0 then
        specName = ns.L[ns.TREE_NAMES[class][tree]]
    end
    ns.sharedScores[key] = {
        realScore = realScore, gearScore = gearScore, stars = stars, class = class, tree = tree,
        specName = specName, time = GetTime(),
    }
    ns:Debug("Shared score from " .. key .. ": " .. tostring(realScore) .. " / " .. gearScore
        .. " / " .. tostring(stars) .. " stars")
end

-- Shared score for a unit, or nil.
function ns.GetSharedScore(unit)
    local key = ns.UnitNameKey(unit)
    return key and ns.sharedScores[key] or nil
end

function ns:CHAT_MSG_ADDON(...)
    OnAddonMessage(...)
end

function ns:GROUP_ROSTER_UPDATE()
    local size = GetNumGroupMembers and GetNumGroupMembers() or 0
    if size > lastGroupSize then Broadcast() end -- someone joined: let them hear us
    lastGroupSize = size
end

ns:On("LOGIN", function()
    local register = (C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix) or RegisterAddonMessagePrefix
    ns.Call(register, PREFIX)
    ns:RegisterEventIfValid("CHAT_MSG_ADDON")
    ns:RegisterEventIfValid("GROUP_ROSTER_UPDATE")
    lastGroupSize = GetNumGroupMembers and GetNumGroupMembers() or 0
end)

-- Our score changed (or was first calculated): tell the others.
local lastMessage
ns:On("PLAYER_SCORE_UPDATED", function()
    local message = OwnMessage()
    if message and message ~= lastMessage then
        lastMessage = message
        Broadcast()
    end
end)

local wasEnabled
ns:On("LOGIN", function() wasEnabled = Enabled() end)
ns:On("SETTINGS_CHANGED", function()
    local enabled = Enabled()
    if enabled == wasEnabled then return end
    wasEnabled = enabled
    if enabled then
        lastMessage = nil
        Broadcast()
    else
        wipe(ns.sharedScores)
    end
end)
