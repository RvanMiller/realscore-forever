-- RealScore: inspecting other players. NotifyInspect asks the server for a
-- player's gear and talents; INSPECT_READY says they have arrived. After that,
-- GetInventoryItemLink(unit, slot) and the inspect talent config are readable
-- until ClearInspectPlayer() or the next inspect.
--
-- WoW Forever can return UnitGUID/UnitName as secret values, so the inspected
-- player is matched by GUID only when both GUIDs are readable. Only one
-- inspect runs at a time.
local _, ns = ...

local INSPECT_TIMEOUT = 4 -- seconds to wait for the server

local pending -- { unit, callback, timer }

local function Finish(ok, reason)
    local request = pending
    if not request then return end
    pending = nil
    request.timer:Cancel()
    request.callback(ok, reason)
end

-- Requests a player's gear and talents. callback(ok, reason) runs when they
-- have arrived (ok = true) or the request failed (ok = false, reason text).
function ns:InspectUnit(unit, callback)
    if not ns.IsTrue(ns.Call(UnitExists, unit)) then
        return callback(false, "nothing selected (" .. unit .. ")")
    end
    if not ns.IsTrue(ns.Call(UnitIsPlayer, unit)) then
        return callback(false, "not a player")
    end
    if pending then
        return callback(false, "another inspect is still running; try again in a moment")
    end
    if ns.IsFalse(ns.Call(CanInspect, unit)) then
        return callback(false, "can't be inspected right now (too far away?)")
    end

    pending = { unit = unit, callback = callback }
    pending.timer = C_Timer.NewTimer(INSPECT_TIMEOUT, function()
        Finish(false, "no answer from the server (out of range?)")
    end)
    ns.Call(NotifyInspect, unit)
end

function ns:INSPECT_READY(guid)
    if not pending then return end
    local expected = ns.Call(UnitGUID, pending.unit)
    if type(guid) == "string" and type(expected) == "string"
        and not ns.IsSecret(guid) and not ns.IsSecret(expected) and guid ~= expected then
        return -- someone else's inspect (e.g. another addon)
    end
    Finish(true)
end
ns:RegisterEventIfValid("INSPECT_READY")

function ns:IsInspecting()
    return pending ~= nil
end

-- Releases the inspect data when we're done reading it, unless the game's own
-- inspect window is open and still using it.
function ns:DoneInspecting()
    if InspectFrame and InspectFrame:IsShown() then return end
    ns.Call(ClearInspectPlayer)
end
