-- RealScore: other players' raid attunements from the Attune addon
-- (by CixiDelmont; a copy is kept in docs/sample_addons/Attune), for players
-- who use Attune but not RealScore.
--
-- Attune's messages (prefix "Attune_Channel", fields separated by "|"):
--   "SILENTSURVEY"                   asks the receiver's Attune for its data;
--                                    it answers by itself, nothing in chat
--   "<Name-Realm>|TOON|<meta...>"    answer, first: who (ignored here)
--   "<Name-Realm>|DONE|<att>-<step>" answer: one per completed step
--   "<Name-Realm>|OVER"              answer, last
--   "<Name-Realm>|SILENTDONE|<att>-<step>"  guild push when a step is completed
--                                    (between |TOON| and |SILENTOVER|)
-- Answers are whispered to whoever asked; pushes go to the guild only.
--
-- RealScore asks a player once per session (ns.RequestAttuneSurvey), after
-- scoring them, when their attunements are still unknown and
-- ns.db.attuneSurvey is on. The surveyed player only gets a line in the
-- Logs tab of Attune's settings ("Received a survey request from ...").
-- A survey answer lists every completed step, so an attunement it doesn't
-- mention is not done; a guild push only says what was just completed.
--
-- /realscore debug share also logs these messages; /realscore shared lists them.
local _, ns = ...

local PREFIX = "Attune_Channel"
local SURVEY = "SILENTSURVEY"

-- Attune step key -> RealScore attunement id (ns.ATTUNEMENTS[].attuneSteps).
local STEP_ATTUNEMENT = {}
for _, attunement in ipairs(ns.ATTUNEMENTS) do
    for _, step in ipairs(attunement.attuneSteps or {}) do STEP_ATTUNEMENT[step] = attunement.id end
end

-- This session's data by name key: { attunements, source = "survey" or "guild push", time }
ns.attuneAddonData = {}
-- Surveys sent this session: [name key] = GetTime()
ns.attuneSurveys = {}

local answering = {} -- [name key] = { [id] = true } while a survey answer arrives

local function Log(...)
    if ns.db and ns.db.debugShare then
        ns:Print("|cff999999[attune]|r", ...)
    end
end

-- Attunements a player's Attune reported, or nil.
function ns.GetAttuneAddonAttunements(nameKey)
    local data = nameKey and ns.attuneAddonData[nameKey]
    return data and data.attunements or nil
end

local function Readable(value)
    if type(value) ~= "string" or ns.IsSecret(value) or value == "" then return nil end
    return value
end

-- Whispers a silent survey to another player's Attune, at most once per
-- player per session. Skipped in combat (tried again on a later score),
-- for the other faction, and when ns.db.attuneSurvey is off.
function ns.RequestAttuneSurvey(unit)
    if not (ns.db and ns.db.attuneSurvey) or InCombatLockdown() then return end
    local key = ns.UnitNameKey(unit)
    if not key or ns.attuneSurveys[key] or ns.IsPlayerUnit(unit) then return end
    if ns.IsFalse(ns.Call(UnitIsConnected, unit)) then return end
    local faction = Readable(ns.Call(UnitFactionGroup, unit))
    if not faction or faction ~= Readable(ns.Call(UnitFactionGroup, "player")) then return end
    local send = (C_ChatInfo and C_ChatInfo.SendAddonMessage) or SendAddonMessage
    if type(send) ~= "function" then return end
    ns.attuneSurveys[key] = GetTime()
    local ok, result = pcall(send, PREFIX, SURVEY, "WHISPER", key)
    Log("Survey sent to " .. key .. (ok and "" or (" (error: " .. tostring(result) .. ")")))
end

local function Store(key, attunements, source)
    local previous = ns.GetAttuneAddonAttunements(key)
    ns.attuneAddonData[key] = { attunements = attunements, source = source, time = GetTime() }
    Log("From " .. key .. " (" .. source .. "): attunements " .. ns.EncodeAttunements(attunements))
    if ns.EncodeAttunements(previous) ~= ns.EncodeAttunements(attunements) then
        ns.OtherAttunementsChanged(key)
    end
end

-- The end of a survey answer: every attunement not reported done isn't.
local function FinishAnswer(key)
    local done = answering[key] or {}
    answering[key] = nil
    local attunements = {}
    for _, attunement in ipairs(ns.ATTUNEMENTS) do
        attunements[attunement.id] = done[attunement.id] or false
    end
    Store(key, attunements, "survey")
end

-- A guild push of a completed step: marks only that attunement done.
local function PushedStep(key, step)
    local id = STEP_ATTUNEMENT[step]
    if not id then return end
    local attunements = {}
    for name, value in pairs(ns.GetAttuneAddonAttunements(key) or {}) do attunements[name] = value end
    attunements[id] = true
    local source = ns.attuneAddonData[key] and ns.attuneAddonData[key].source or "guild push"
    Store(key, attunements, source)
end

local function OnAttuneMessage(text, channel, sender)
    text, sender = Readable(text), Readable(sender)
    if not (text and sender and #text <= 255) then return end
    local key = Ambiguate and Ambiguate(sender, "none") or sender
    if key == ns.UnitNameKey("player") then return end
    local kind, rest = text:match("^[^|]*|(%u+)|?(.*)$")
    if not kind then return end -- a survey request from someone else, or a version check
    channel = Readable(channel) or "?"

    if kind == "SILENTDONE" then
        if channel == "GUILD" then PushedStep(key, rest) end
        return
    end
    -- The rest answer a survey: only accept answers to ours.
    if channel ~= "WHISPER" or not ns.attuneSurveys[key] then
        -- Shown once per answer; a sender we surveyed under another name
        -- form would land here.
        if kind == "TOON" and channel == "WHISPER" then
            Log("Ignored an answer from " .. tostring(sender) .. ": not surveyed by us")
        end
        return
    end
    if kind == "TOON" then
        answering[key] = answering[key] or {}
    elseif kind == "DONE" then
        answering[key] = answering[key] or {}
        local id = STEP_ATTUNEMENT[rest]
        if id then answering[key][id] = true end
    elseif kind == "OVER" then
        FinishAnswer(key)
    end
end

ns:On("LOGIN", function()
    ns:OnAddonMessage(PREFIX, OnAttuneMessage)
end)
