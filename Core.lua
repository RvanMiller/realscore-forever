-- RealScore: core bootstrap (namespace, saved variables, events, safe API helpers)
local ADDON_NAME, ns = ...

local GetMetadata = (C_AddOns and C_AddOns.GetAddOnMetadata) or GetAddOnMetadata
-- The packager replaces @project-version@ in the TOC with the release tag;
-- a development copy still has the placeholder.
ns.version = GetMetadata(ADDON_NAME, "Version")
if not ns.version or ns.version:find("@", 1, true) then ns.version = "dev" end

local defaults = {
    showGearScore = true,      -- also show the traditional ilvl-based Gear Score
    showGearRank = true,       -- Milestones: stars for gear milestones (hit cap, ...)
    showCharacterScore = true, -- scores on the character sheet
    showUnitTooltip = true,    -- scores in player tooltips
    tooltipInspect = true,     -- inspect players on mouseover to get their scores
    showItemTooltip = true,    -- item value and upgrade difference in item tooltips
    shareScores = true,        -- send/receive scores with other RealScore users
    attuneSurvey = true,       -- ask other players' Attune addon for their raid attunements (Systems/AttuneAddon.lua)
    detailsModifier = "ALT",   -- hold this key for more details in tooltips (ns.DETAILS_MODIFIERS)
    debug = false,
    debugShare = false,        -- log score sharing messages sent and received (Systems/Share.lua)
    logInspects = false,       -- save inspected players to RealScoreLog (Systems/Log.lua)
    logUnknowns = false,       -- save enchants and stats RealScore can't read to RealScoreUnknowns (Systems/Unknowns.lua)
    -- No defaults (Systems/Telemetry.lua): telemetryConsent (nil until the
    -- player answers the consent dialog), telemetryId (random, made when first
    -- needed), telemetryReminded (time of the last reminder to share).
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
-- Internal messages between RealScore's own modules:
--   ns:On("NAME", fn) to listen, ns:Fire("NAME", ...) to send.
--   LOGIN                 player logged in (saved variables ready)
--   PLAYER_CHANGED        the player's gear, talents or attunements changed (reason)
--   PLAYER_SCORE_UPDATED  ns.playerResult has a new score
--   SETTINGS_CHANGED      a setting in ns.db changed
--   DETAILS_KEY_CHANGED   the details key (ns.db.detailsModifier) was pressed or released
--   OTHER_SCORED          another player was scored from a complete inspect while
--                         the inspect log is on (key, result, talentList)
--   OTHER_ATTUNEMENTS     another player's raid attunements arrived or changed
--                         (name key, from ns.UnitNameKey)
-- ------------------------------------------------------------

local listeners = {}

function ns:On(name, fn)
    listeners[name] = listeners[name] or {}
    table.insert(listeners[name], fn)
end

function ns:Fire(name, ...)
    for _, fn in ipairs(listeners[name] or {}) do
        local ok, err = pcall(fn, ...)
        if not ok then self:Debug("Error in " .. name .. " listener: " .. tostring(err)) end
    end
end

-- ------------------------------------------------------------
-- Tooltips: runs fn(tooltip) after the game fills a tooltip of the given
-- type ("Unit" or "Item"); falls back to the older OnTooltipSet* scripts.
-- ------------------------------------------------------------

function ns.AddTooltipPostCall(dataType, fallbackScript, fn)
    local function Safe(tooltip)
        local ok, err = pcall(fn, tooltip)
        if not ok then ns:Debug("Tooltip error: " .. tostring(err)) end
    end
    if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall
        and Enum and Enum.TooltipDataType and Enum.TooltipDataType[dataType] then
        if pcall(TooltipDataProcessor.AddTooltipPostCall, Enum.TooltipDataType[dataType], Safe) then return end
    end
    if GameTooltip and GameTooltip.HookScript then
        pcall(GameTooltip.HookScript, GameTooltip, fallbackScript, Safe)
    end
end

-- ------------------------------------------------------------
-- Details key: holding it shows more in tooltips (milestone amounts, ...).
-- ------------------------------------------------------------

-- The keys that can be chosen, in the order the settings page lists them.
ns.DETAILS_MODIFIERS = { "ALT", "SHIFT", "CTRL" }

local MODIFIER_IS_DOWN = { ALT = "IsAltKeyDown", SHIFT = "IsShiftKeyDown", CTRL = "IsControlKeyDown" }
local MODIFIER_TEXT = { ALT = "ALT_KEY_TEXT", SHIFT = "SHIFT_KEY_TEXT", CTRL = "CTRL_KEY_TEXT" }
local MODIFIER_FALLBACK = { ALT = "Alt", SHIFT = "Shift", CTRL = "Ctrl" }

-- The chosen details key ("ALT", "SHIFT" or "CTRL"); Alt if the saved value is unknown.
function ns.DetailsModifier()
    local key = ns.db and ns.db.detailsModifier
    return MODIFIER_IS_DOWN[key] and key or "ALT"
end

-- A key's name as the game writes it ("Alt"), translated.
function ns.ModifierLabel(key)
    local text = _G[MODIFIER_TEXT[key] or ""]
    return type(text) == "string" and text ~= "" and text or MODIFIER_FALLBACK[key] or tostring(key)
end

-- Whether the details key is held down now.
function ns.DetailsKeyDown()
    local down = ns.Call(_G[MODIFIER_IS_DOWN[ns.DetailsModifier()]])
    -- Older clients return 1 or nil instead of true or false.
    return not ns.IsSecret(down) and down and down ~= 0 and true or false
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

-- Addon messages: ns:OnAddonMessage(prefix, fn) registers the prefix and
-- calls fn(text, channel, sender) for each message on it. Call at LOGIN.
local addonMessageHandlers = {}

function ns:OnAddonMessage(prefix, fn)
    addonMessageHandlers[prefix] = fn
    local register = (C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix) or RegisterAddonMessagePrefix
    ns.Call(register, prefix)
    ns:RegisterEventIfValid("CHAT_MSG_ADDON")
end

function ns:CHAT_MSG_ADDON(prefix, text, channel, sender)
    if type(prefix) ~= "string" or ns.IsSecret(prefix) then return end
    local handler = addonMessageHandlers[prefix]
    if handler then handler(text, channel, sender) end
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
    self:Fire("LOGIN")
end

-- key: "LALT", "RSHIFT", "LCTRL", ... (left or right key).
ns:RegisterEventIfValid("MODIFIER_STATE_CHANGED")
function ns:MODIFIER_STATE_CHANGED(key)
    if not self.db or type(key) ~= "string" or ns.IsSecret(key) then return end
    if key:sub(2) == self.DetailsModifier() then self:Fire("DETAILS_KEY_CHANGED") end
end
