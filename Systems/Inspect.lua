-- RealScore: inspecting other players. NotifyInspect asks the server for a
-- player's gear and talents; INSPECT_READY says they have arrived. After that,
-- GetInventoryItemLink(unit, slot) and the inspect talent config are readable
-- until ClearInspectPlayer() or the next inspect.
--
-- The inspect data is shared with the game's inspect window and other addons,
-- so RealScore steps aside for them:
--   * any NotifyInspect that isn't ours (the inspect window, another addon)
--     cancels our request and pauses our automatic inspects for YIELD_TIME;
--   * we only clear the data if the latest inspect was ours, the inspect
--     window is closed, and only after every other INSPECT_READY handler has
--     run (the window opens in its own handler, after ours).
--
-- WoW Forever can return UnitGUID/UnitName as secret values, so the inspected
-- player is matched by GUID only when both GUIDs are readable. Only one
-- inspect runs at a time, from the request until ns:DoneInspecting().
local _, ns = ...

local INSPECT_TIMEOUT = 4 -- seconds to wait for the server
local YIELD_TIME = 10     -- seconds to leave inspects alone after someone else's

local pending           -- { unit, callback, timer } while waiting for the server
local reading = false   -- between INSPECT_READY and ns:DoneInspecting()
local interrupted = false -- someone else inspected while we were reading
local ownCall = false   -- true while we are calling NotifyInspect ourselves
local latestIsOurs = false -- whether the most recent NotifyInspect was ours
local othersUntil = 0   -- GetTime() until which someone else's inspect has priority

local function InspectWindowShown()
    return InspectFrame and InspectFrame:IsShown() and true or false
end

local READ_TIMEOUT = 15 -- give up on a reader that never calls ns:DoneInspecting()
local readCount = 0

local function Finish(ok, reason)
    local request = pending
    if not request then return end
    pending = nil
    request.timer:Cancel()
    reading = ok
    if ok then
        readCount = readCount + 1
        local thisRead = readCount
        C_Timer.After(READ_TIMEOUT, function()
            if reading and readCount == thisRead then ns:DoneInspecting() end
        end)
    end
    request.callback(ok, reason)
end

-- Someone else (the game's inspect window, another addon) called NotifyInspect.
local function OnOtherInspect()
    latestIsOurs = false
    othersUntil = GetTime() + YIELD_TIME
    if reading then interrupted = true end
    if pending then
        ns:Debug("Inspect cancelled: the game or another addon is inspecting")
        Finish(false, "the game or another addon started an inspect; try again in a moment")
    end
end

if type(hooksecurefunc) == "function" and type(NotifyInspect) == "function" then
    hooksecurefunc("NotifyInspect", function()
        if not ownCall then OnOtherInspect() end
    end)
end

-- Requests a player's gear and talents. callback(ok, reason) runs when they
-- have arrived (ok = true) or the request failed (ok = false, reason text).
-- After ok = true, read what you need, then call ns:DoneInspecting().
function ns:InspectUnit(unit, callback)
    if not ns.IsTrue(ns.Call(UnitExists, unit)) then
        return callback(false, "nothing selected (" .. unit .. ")")
    end
    if not ns.IsTrue(ns.Call(UnitIsPlayer, unit)) then
        return callback(false, "not a player")
    end
    if pending or reading then
        return callback(false, "another inspect is still running; try again in a moment")
    end
    if ns.IsFalse(ns.Call(CanInspect, unit)) then
        return callback(false, "can't be inspected right now (too far away?)")
    end

    pending = { unit = unit, callback = callback }
    pending.timer = C_Timer.NewTimer(INSPECT_TIMEOUT, function()
        Finish(false, "no answer from the server (out of range?)")
    end)
    interrupted = false
    latestIsOurs = true
    ownCall = true
    ns.Call(NotifyInspect, unit)
    ownCall = false
end

function ns:INSPECT_READY(guid)
    if not pending then return end
    local expected = ns.Call(UnitGUID, pending.unit)
    if type(guid) == "string" and type(expected) == "string"
        and not ns.IsSecret(guid) and not ns.IsSecret(expected) and guid ~= expected then
        return -- an answer to an older request
    end
    Finish(true)
end
ns:RegisterEventIfValid("INSPECT_READY")

-- Whether one of our inspects is running (waiting or being read).
function ns:IsInspecting()
    return pending ~= nil or reading
end

-- Whether someone else inspected while we were reading: the data may now
-- belong to another player.
function ns:InspectInterrupted()
    return interrupted
end

-- Whether an automatic (unrequested) inspect would disturb nobody now.
function ns:CanInspectQuietly()
    return not ns:IsInspecting() and GetTime() >= othersUntil and not InspectWindowShown()
end

-- Call when finished reading an inspected unit. Releases the inspect data,
-- unless the game's inspect window or another addon is using it.
function ns:DoneInspecting()
    if not reading then return end
    reading = false
    interrupted = false
    if not latestIsOurs then return end
    -- Wait a frame: other INSPECT_READY handlers, such as the inspect window
    -- opening, run after ours.
    C_Timer.After(0, function()
        if latestIsOurs and not ns:IsInspecting() and not InspectWindowShown() then
            ns.Call(ClearInspectPlayer)
        end
    end)
end
