-- RealScore: sharing scores between RealScore users over the hidden addon
-- message channel, so their tooltips can show each other's scores without
-- an inspect (out of range, in combat, or when inspects are slow).
--
-- Each copy sends its own score to its group and guild: at login, when its
-- score changes, and when the group grows (so newcomers hear everyone).
-- Message: "2:<CLASS>:<tree 0-3>:<RealScore or ->:<GearScore>:<milestone stars or ->:<attunements or ->"
-- (the stars and attunements fields were added later; messages without them
-- are still read). Attunements: "<attuned flags>/<known flags>", see
-- ns.EncodeAttunements; they let an inspect count the Raid attunements
-- milestone, which can't be seen otherwise.
-- Protocol 2: RealScores are scaled by spec (ns.SpecScale). Protocol 1 scores
-- aren't, so they're ignored rather than shown next to scaled ones. (Up to
-- 0.1.0-beta.6 every scale was 1; those versions still send protocol 2, so
-- their casters' shared scores are lower and their healers' and tanks' higher
-- than this version's, until they update. An inspect replaces a shared score.)
--
-- Shared scores are what the other player's addon reports, so they can't be
-- verified: tooltips label them "shared", and a score from an inspect always
-- takes their place.
--
-- /realscore debug share logs every message sent and received (and why one
-- was ignored); /realscore shared lists this session's.
local _, ns = ...

local PREFIX = "RealScore"
local PROTOCOL = "2"
local SEND_THROTTLE = 15 -- seconds between messages on one channel
local MAX_SCORE = 99999
local MAX_STARS = 20     -- sanity limit; newer versions may have more milestones than this one

-- Received scores this session:
--   [name key] = { realScore, gearScore, stars, attunements, class, tree, specName, time, channel }
ns.sharedScores = {}

local lastSent = {}      -- [channel] = GetTime()
local sendScheduled = {} -- [channel] = true while a delayed send is waiting
local lastGroupSize = 0

-- This session's sends, for /realscore shared: [channel] = { message, time, result }
ns.shareSent = {}

local function Enabled()
    return ns.db and ns.db.shareScores
end

-- Share log in chat, with /realscore debug share.
local function Log(...)
    if ns.db and ns.db.debugShare then
        ns:Print("|cff999999[share]|r", ...)
    end
end

local function OwnMessage()
    local result = ns.playerResult
    if not (result and result.spec and result.spec.class) then return nil end
    local realScore = result.score and tostring(result.score.total) or "-"
    local stars = result.rank and tostring(result.rank.stars) or "-"
    local attunements = ns.EncodeAttunements(ns.GetPlayerAttunements())
    return table.concat({ PROTOCOL, result.spec.class, result.spec.tree or 0, realScore, result.gearScore, stars,
        attunements }, ":")
end

-- What SendAddonMessage returned, as text: older clients return true or
-- false, newer ones an Enum.SendAddonMessageResult (0 = success).
local function SendResultText(ok, result)
    if not ok then return "error: " .. tostring(result) end
    if result == nil or result == true or result == 0 then return "ok" end
    if result == false then return "refused by the game" end
    local names = Enum and Enum.SendAddonMessageResult
    if type(names) == "table" then
        for name, value in pairs(names) do
            if value == result then return "refused by the game: " .. name end
        end
    end
    return "refused by the game: " .. tostring(result)
end

local function SendNow(channel)
    sendScheduled[channel] = nil
    if not Enabled() then return end
    local message = OwnMessage()
    if not message then
        Log("Not sent to " .. channel .. ": no score yet")
        return
    end
    lastSent[channel] = GetTime()
    local send = (C_ChatInfo and C_ChatInfo.SendAddonMessage) or SendAddonMessage
    if type(send) ~= "function" then
        Log("Not sent to " .. channel .. ": this client has no SendAddonMessage")
        return
    end
    local result = SendResultText(pcall(send, PREFIX, message, channel))
    ns.shareSent[channel] = { message = message, time = GetTime(), result = result }
    Log("Sent to " .. channel .. ": " .. message .. " (" .. result .. ")")
end

-- Sends now, or once the channel's throttle has passed (latest score wins).
local function Send(channel)
    if sendScheduled[channel] then return end
    local wait = SEND_THROTTLE - (GetTime() - (lastSent[channel] or -SEND_THROTTLE))
    if wait <= 0 then
        SendNow(channel)
    else
        sendScheduled[channel] = true
        Log(string.format("Sending to %s in %.0f s (one message per %d s)", channel, wait, SEND_THROTTLE))
        C_Timer.After(wait, function() SendNow(channel) end)
    end
end

-- The channels to send to now: guild, and the group (instance group too).
local function Channels()
    local channels = {}
    if IsInGuild and IsInGuild() then channels[#channels + 1] = "GUILD" end
    if IsInGroup then
        if LE_PARTY_CATEGORY_INSTANCE and IsInGroup(LE_PARTY_CATEGORY_INSTANCE) then
            channels[#channels + 1] = "INSTANCE_CHAT"
        end
        if IsInRaid and IsInRaid(LE_PARTY_CATEGORY_HOME) then
            channels[#channels + 1] = "RAID"
        elseif IsInGroup(LE_PARTY_CATEGORY_HOME) then
            channels[#channels + 1] = "PARTY"
        end
    end
    return channels
end

local function Broadcast(reason)
    if not Enabled() then return end
    local channels = Channels()
    if #channels == 0 then
        Log("Nothing sent (" .. reason .. "): not in a guild or group")
        return
    end
    Log("Sending (" .. reason .. ") to " .. table.concat(channels, ", "))
    for _, channel in ipairs(channels) do Send(channel) end
end

-- Parses a message strictly; anything malformed is ignored.
-- Returns class, tree, realScore, gearScore, stars, attunements; or nil and why not.
local function Parse(text)
    if type(text) ~= "string" or #text > 64 then return nil, "too long" end
    local fields = {}
    for field in (text .. ":"):gmatch("([^:]*):") do fields[#fields + 1] = field end
    local protocol = fields[1]
    if not protocol:match("^%d+$") then return nil, "malformed" end
    if protocol ~= PROTOCOL then return nil, "protocol " .. protocol .. ", this version reads " .. PROTOCOL end
    if #fields < 5 or #fields > 7 then return nil, "malformed" end
    local class, tree, realScore, gearScore = fields[2], fields[3], fields[4], fields[5]
    local stars, attunements = fields[6] or "", fields[7] or ""
    if not (class:match("^%u+$") and tree:match("^%d$") and realScore:match("^[%d%-]+$")
        and gearScore:match("^%d+$") and stars:match("^[%d%-]*$") and attunements:match("^[%d/%-]*$")) then
        return nil, "malformed"
    end
    if not ns.TREE_NAMES[class] then return nil, "unknown class" end
    tree = tonumber(tree)
    gearScore = tonumber(gearScore)
    realScore = realScore ~= "-" and tonumber(realScore) or nil
    stars = tonumber(stars) -- nil for "-" or a message without the field
    if tree > 3 or gearScore > MAX_SCORE or (realScore and realScore > MAX_SCORE) then return nil, "out of range" end
    if stars and stars > MAX_STARS then return nil, "too many stars" end
    return class, tree, realScore, gearScore, stars, ns.DecodeAttunements(attunements)
end

local function OnAddonMessage(text, channel, sender)
    channel = type(channel) == "string" and not ns.IsSecret(channel) and channel or "?"
    if not Enabled() then
        Log("Ignored a message on " .. channel .. ": sharing is off")
        return
    end
    if type(sender) ~= "string" or ns.IsSecret(sender) or ns.IsSecret(text) then
        Log("Ignored a message on " .. channel .. ": sender or text hidden by the game")
        return
    end
    local key = Ambiguate and Ambiguate(sender, "none") or sender
    if key == ns.UnitNameKey("player") then
        Log("Heard our own message on " .. channel) -- the channel echoes it back: sending works
        return
    end

    local class, tree, realScore, gearScore, stars, attunements = Parse(text) -- on failure, tree is the reason
    if not class then
        Log("Ignored from " .. key .. " on " .. channel .. ": " .. tostring(tree) .. " (" .. tostring(text) .. ")")
        return
    end
    local specName
    if tree > 0 then
        specName = ns.L[ns.TREE_NAMES[class][tree]]
    end
    local previous = ns.sharedScores[key]
    ns.sharedScores[key] = {
        realScore = realScore, gearScore = gearScore, stars = stars, attunements = attunements,
        class = class, tree = tree, specName = specName, time = GetTime(), channel = channel,
    }
    Log(string.format("From %s on %s: %s %s, RealScore %s, GearScore %d, %s stars, attunements %s", key, channel,
        specName or "no spec", class, tostring(realScore or "-"), gearScore, tostring(stars or "-"),
        ns.EncodeAttunements(attunements)))
    -- New or changed attunements: the stars of their cached score may change.
    if ns.EncodeAttunements(attunements) ~= ns.EncodeAttunements(previous and previous.attunements) then
        ns.OtherAttunementsChanged(key)
    end
end

-- Shared score for a unit, or nil.
function ns.GetSharedScore(unit)
    local key = ns.UnitNameKey(unit)
    return key and ns.sharedScores[key] or nil
end

function ns:GROUP_ROSTER_UPDATE()
    local size = GetNumGroupMembers and GetNumGroupMembers() or 0
    if size > lastGroupSize then Broadcast("someone joined the group") end -- let them hear us
    lastGroupSize = size
end

ns:On("LOGIN", function()
    ns:OnAddonMessage(PREFIX, OnAddonMessage)
    ns:RegisterEventIfValid("GROUP_ROSTER_UPDATE")
    lastGroupSize = GetNumGroupMembers and GetNumGroupMembers() or 0
end)

-- Our score changed (or was first calculated): tell the others.
local lastMessage
ns:On("PLAYER_SCORE_UPDATED", function()
    local message = OwnMessage()
    if message and message ~= lastMessage then
        lastMessage = message
        Broadcast("score calculated or changed")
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
        Broadcast("sharing turned on")
    else
        wipe(ns.sharedScores)
    end
end)
