-- RealScore: opt-in sharing of debug data with the RealScore author, the way
-- QuestieTrace does it for Questie. Addons can't send anything over the
-- network or write files, so sharing is done by hand:
--
--   1. Consent. The first time someone logs in, UI/Telemetry.lua asks once.
--      ns.db.telemetryConsent: nil = not asked yet, true = yes, false = no.
--      Yes turns on the inspect log (Systems/Log.lua) and the unknowns log
--      (Systems/Unknowns.lua); no turns them off. Either can be changed later
--      on the settings page or with /realscore telemetry on|off.
--   2. Export. /realscore export (also the settings page and the reminder's
--      link) builds an export string from what is in the two logs, shown in
--      a window to copy.
--   3. The player pastes it at ns.REPORT_URL (or sends it to the author) and
--      clicks "I sent this", which removes what was sent from the logs, so the
--      next export only has new data. Closing the window keeps everything.
--
-- Nothing in an export identifies a player: snapshots carry an anonymous
-- player ID (ns.InspectLogPlayerId) instead of the key, GUID, name, surname
-- and guild, and only the fields in EXPORTED_FIELDS are copied. The export
-- also carries a random ID for this installation (ns.db.telemetryId), so
-- exports from one person can be told apart from another's.
--
-- Export string: "!RealScore:1!" .. base64(deflate(CBOR(payload))) .. "!End:RealScore:1!"
-- The prefix names the format; the suffix shows whether a paste was cut off.
-- tools/inspect_log_to_sqlite.py reads export strings into the same database
-- as saved variables files.
--
-- payload = {
--   format = "RealScore", exportVersion = 1, addon, client, locale, reporter, generatedAt,
--   logSchema, items = { [itemString] = item },        as in RealScoreLog
--   snapshots = { snapshot, ... },                     EXPORTED_FIELDS + player
--   unknownsSchema, unknowns = { enchants = { entry, ... }, stats = {...}, equip = {...} },
--                                                      entries with their key in `key`
-- }
local _, ns = ...

-- Where players paste their export. Empty: the window asks them to send it to
-- the author instead, without an address.
-- TODO: set this once there is a page to paste to.
ns.REPORT_URL = ""

local EXPORT_VERSION = 1
local PREFIX = "!RealScore:" .. EXPORT_VERSION .. "!"
local SUFFIX = "!End:RealScore:" .. EXPORT_VERSION .. "!"

-- Snapshot fields that are shared (see Snapshot() in Systems/Log.lua). Left
-- out on purpose: key, guid, name, realm (the surname) and guild.
local EXPORTED_FIELDS = {
    "level", "class", "race", "sex", "zone", "instanceType", "time", "lastSeen", "seen", "addon",
    "tree", "specName", "treePoints", "talents", "gear",
    "realScore", "gearScore", "scale", "customWeights", "customTargets",
    "amounts", "statPoints", "hitCap", "unmapped", "talentHit", "talentDef", "talentWeights",
    "role", "stars", "maxStars", "incomplete", "talentsUnread", "milestones",
}

-- Unknowns entry fields that are shared (see Systems/Unknowns.lua).
local UNKNOWN_FIELDS = { "text", "enchantID", "value", "keys", "items", "item", "name", "first", "last" }

-- ------------------------------------------------------------
-- Consent
-- ------------------------------------------------------------

function ns.SetTelemetryConsent(granted)
    granted = granted and true or false
    ns.db.telemetryConsent = granted
    ns.SetInspectLog(granted)
    ns.SetUnknownsLog(granted)
    ns:Fire("SETTINGS_CHANGED")
end

-- A random ID for this installation, made the first time it is needed.
local function ReporterId()
    if type(ns.db.telemetryId) ~= "string" then
        local chars, digits = {}, "0123456789abcdef"
        for i = 1, 16 do
            local n = math.random(1, 16)
            chars[i] = digits:sub(n, n)
        end
        ns.db.telemetryId = table.concat(chars)
    end
    return ns.db.telemetryId
end

-- How much there is to share: snapshots, unknowns entries.
function ns.TelemetryCounts()
    local snapshots = ns.InspectLogForExport()
    local unknowns, log = 0, ns.UnknownsLog()
    for _, name in ipairs(ns.UNKNOWNS_LISTS) do
        for _ in pairs(log and log[name] or {}) do unknowns = unknowns + 1 end
    end
    return snapshots and #snapshots or 0, unknowns
end

-- ------------------------------------------------------------
-- Payload
-- ------------------------------------------------------------

-- Builds the payload from what is in the logs now. Returns:
--   payload  the data to encode (copies at the top, the logs' own tables below)
--   shared   what to remove from the logs once the player confirms they sent it
--   stats    { snapshots, players, items, unknowns } for the export window;
--            nothing to share if snapshots and unknowns are both 0
function ns.BuildExport()
    local version, build = ns.Call(GetBuildInfo)
    local payload = {
        format = "RealScore", exportVersion = EXPORT_VERSION, addon = ns.version,
        client = tostring(version or "?") .. " (" .. tostring(build or "?") .. ")",
        locale = ns.Call(GetLocale), reporter = ReporterId(), generatedAt = time(),
        logSchema = ns.INSPECT_LOG_SCHEMA, items = {}, snapshots = {},
        unknownsSchema = ns.UNKNOWNS_SCHEMA, unknowns = {},
    }
    local shared = { snapshots = {}, unknowns = {} }
    local stats = { snapshots = 0, players = 0, items = 0, unknowns = 0 }

    local snapshots, items = ns.InspectLogForExport()
    local players = {}
    for _, snapshot in ipairs(snapshots or {}) do
        local copy = { player = ns.InspectLogPlayerId(snapshot.key) }
        for _, field in ipairs(EXPORTED_FIELDS) do copy[field] = snapshot[field] end
        payload.snapshots[#payload.snapshots + 1] = copy
        shared.snapshots[#shared.snapshots + 1] = snapshot
        if not players[copy.player] then
            players[copy.player] = true
            stats.players = stats.players + 1
        end
        for _, worn in ipairs(snapshot.gear) do
            if not payload.items[worn.item] and items[worn.item] then
                payload.items[worn.item] = items[worn.item]
                stats.items = stats.items + 1
            end
        end
    end
    stats.snapshots = #payload.snapshots

    -- Lists of entries rather than maps by key: enchant keys can be numbers,
    -- and a map with keys 1..n would be encoded as an array.
    local log = ns.UnknownsLog()
    for _, name in ipairs(ns.UNKNOWNS_LISTS) do
        local list = {}
        for key, entry in pairs(log and log[name] or {}) do
            local copy = { key = key }
            for _, field in ipairs(UNKNOWN_FIELDS) do copy[field] = entry[field] end
            list[#list + 1] = copy
            shared.unknowns[#shared.unknowns + 1] = { list = name, key = key, entry = entry }
        end
        payload.unknowns[name] = list
        stats.unknowns = stats.unknowns + #list
    end

    return payload, shared, stats
end

-- The player sent the export: remove what was in it from the logs.
function ns.ConfirmExportSent(shared)
    ns.RemoveSharedSnapshots(shared.snapshots)
    ns.RemoveSharedUnknowns(shared.unknowns)
end

-- ------------------------------------------------------------
-- Encoding: CBOR, Deflate (the game's C_EncodingUtil), then base64
-- ------------------------------------------------------------

function ns.CanEncodeExport()
    local util = C_EncodingUtil
    return type(util) == "table" and type(util.SerializeCBOR) == "function"
        and type(util.CompressString) == "function"
        and type(Enum) == "table" and type(Enum.CompressionMethod) == "table"
        and Enum.CompressionMethod.Deflate ~= nil
end

local function Compress(payload)
    return pcall(function()
        local cbor = C_EncodingUtil.SerializeCBOR(payload)
        local level = Enum.CompressionLevel and Enum.CompressionLevel.Default
        return C_EncodingUtil.CompressString(cbor, Enum.CompressionMethod.Deflate, level)
    end)
end

-- Removes secret values (keys or values) from a table, in place. The client
-- refuses to serialize them, and they are never written to saved variables
-- anyway, so a log read live may have one that a /reload would have dropped.
-- Returns how many were removed.
local function RemoveSecrets(value, visited)
    visited[value] = true
    local removed = 0
    for key, child in pairs(value) do
        if ns.IsSecret(key) or ns.IsSecret(child)
            or (type(child) == "table" and type(canaccesstable) == "function" and not canaccesstable(child)) then
            value[key] = nil
            removed = removed + 1
        elseif type(child) == "table" and not visited[child] then
            removed = removed + RemoveSecrets(child, visited)
        end
    end
    return removed
end

local B64 = {}
do
    local alphabet = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
    for i = 1, 64 do B64[i - 1] = alphabet:sub(i, i) end
end
local BASE64_CHUNK = 24000 -- bytes per step; a multiple of 3, so chunks join seamlessly

-- Standard base64 (with = padding), calling yield() between chunks if given.
local function Base64(data, yield)
    local encode = C_EncodingUtil and C_EncodingUtil.EncodeBase64
    if type(encode) == "function" then
        local ok, text = pcall(encode, data)
        if ok and type(text) == "string" and not ns.IsSecret(text) then return text end
    end
    local floor, chunks = math.floor, {}
    for start = 1, #data, BASE64_CHUNK do
        if yield and start > 1 then yield() end
        local out = {}
        for i = start, math.min(start + BASE64_CHUNK, #data + 1) - 1, 3 do
            local a, b, c = data:byte(i, i + 2)
            local n = a * 65536 + (b or 0) * 256 + (c or 0)
            out[#out + 1] = B64[floor(n / 262144)] .. B64[floor(n / 4096) % 64]
                .. (b and B64[floor(n / 64) % 64] or "=") .. (c and B64[n % 64] or "=")
        end
        chunks[#chunks + 1] = table.concat(out)
    end
    return table.concat(chunks)
end

-- The export string for a payload from ns.BuildExport, or nil and why not.
-- yield: called between slow steps, to spread the work over several frames
-- (from a coroutine). May remove secret values from the logs (see RemoveSecrets).
function ns.EncodeExport(payload, yield)
    if not ns.CanEncodeExport() then return nil, "codec" end
    local ok, compressed = Compress(payload)
    if not ok then
        local cleaned, removed = pcall(RemoveSecrets, payload, {})
        if cleaned and removed > 0 then
            ns:Debug("Export: removed " .. removed .. " secret values")
            ok, compressed = Compress(payload)
        end
    end
    if not ok or type(compressed) ~= "string" then
        local textOk, text = pcall(tostring, compressed)
        return nil, textOk and type(text) == "string" and text or "unknown error"
    end
    if yield then yield() end
    return PREFIX .. Base64(compressed, yield) .. SUFFIX
end
