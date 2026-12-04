-- RealScore: core bootstrap (namespace, saved variables, events, safe API helpers)
local ADDON_NAME, ns = ...

local GetMetadata = (C_AddOns and C_AddOns.GetAddOnMetadata) or GetAddOnMetadata
ns.version = GetMetadata(ADDON_NAME, "Version") or "dev"

local defaults = {
    showGearScore = true, -- also show the traditional ilvl-based Gear Score
    debug = false,
}

-- ------------------------------------------------------------
-- Safe API helpers
-- WoW Forever runs a modern client: some API results can be "secret" values
-- that addons must not inspect, and some legacy functions don't exist.
-- ------------------------------------------------------------

function ns.IsSecret(value)
    return type(issecretvalue) == "function" and issecretvalue(value) or false
end

-- The value if it is a readable number, else nil.
function ns.Num(value)
    if type(value) == "number" and not ns.IsSecret(value) then return value end
    return nil
end

-- True only for a readable `true` (comparing a secret value can raise an error).
function ns.IsTrue(value)
    return not ns.IsSecret(value) and value == true
end

-- True only for a readable `false`.
function ns.IsFalse(value)
    return not ns.IsSecret(value) and value == false
end

-- Whether a unit token refers to the player.
function ns.IsPlayerUnit(unit)
    return unit == "player" or ns.IsTrue(ns.Call(UnitIsUnit, unit, "player"))
end

local function PassResults(ok, ...)
    if not ok then return nil end
    return ...
end

-- Calls fn(...) if it exists; returns its results, or nil if it is missing or errors.
-- Callers still check individual results with ns.IsSecret.
function ns.Call(fn, ...)
    if type(fn) ~= "function" then return nil end
    return PassResults(pcall(fn, ...))
end

-- Calls fn() every `interval` seconds until it returns true or `tries` runs out.
-- fn receives `isLastTry` so it can finish with whatever it has.
function ns.Retry(fn, tries, interval)
    tries, interval = tries or 10, interval or 0.5
    local attempt = 0
    local function step()
        attempt = attempt + 1
        if fn(attempt >= tries) or attempt >= tries then return end
        C_Timer.After(interval, step)
    end
    step()
end

-- ------------------------------------------------------------
-- Output
-- ------------------------------------------------------------

function ns:Print(...)
    print("|cff33ff99RealScore|r:", ...)
end

function ns:Debug(...)
    if self.db and self.db.debug then
        self:Print("|cff999999[debug]|r", ...)
    end
end

-- ------------------------------------------------------------
-- Events: any ns:EVENT_NAME(...) method handles that event.
-- ------------------------------------------------------------

local frame = CreateFrame("Frame")
ns.eventFrame = frame
frame:SetScript("OnEvent", function(_, event, ...)
    local handler = ns[event]
    if handler then handler(ns, ...) end
end)

-- Registers an event only if this client knows it (unknown events raise an error).
function ns:RegisterEventIfValid(event)
    if C_EventUtils and C_EventUtils.IsEventValid and not C_EventUtils.IsEventValid(event) then
        return false
    end
    return (pcall(frame.RegisterEvent, frame, event))
end

frame:RegisterEvent("ADDON_LOADED")
frame:RegisterEvent("PLAYER_LOGIN")

function ns:ADDON_LOADED(name)
    if name ~= ADDON_NAME then return end
    RealScoreDB = RealScoreDB or {}
    for key, value in pairs(defaults) do
        if RealScoreDB[key] == nil then RealScoreDB[key] = value end
    end
    self.db = RealScoreDB
    frame:UnregisterEvent("ADDON_LOADED")
end

function ns:PLAYER_LOGIN()
    self:Debug("v" .. self.version .. " loaded. Type /realscore for commands.")
end
