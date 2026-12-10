-- RealScore: the inspect log, for tuning weights and milestones from real
-- players' gear. Off unless turned on (/realscore log on). While it is on,
-- every other player scored from a complete inspect (mouseover, /realscore
-- score target, ...) is saved to RealScoreLog, a saved variable of its own.
--
-- Addons can't write files: the game writes saved variables to
-- WTF\Account\<account>\SavedVariables\RealScore.lua at logout or /reload
-- (not after a crash). tools/inspect_log_to_sqlite.py turns that file into
-- an SQLite database.
--
-- RealScoreLog = {
--   schema = 1,
--   items = { [itemString] = { name, itemLevel, quality, equipLoc,
--                              stats = { [gameKey] = value },
--                              enchant = { text, stats = { [gameKey] = value } } or nil } },
--   snapshots = { snapshot, ... }   oldest first; see Snapshot()
-- }
-- Items are stored once, by item string (which includes the enchant and
-- random suffix), with the raw stats the game reports (without the enchant)
-- and the enchant's text and the stats read from it (empty if not
-- understood): enough to rescore a snapshot with other weights offline.
-- Item scores in snapshots include the enchant. Seeing a player again with the same
-- gear and talents updates their latest snapshot (lastSeen, seen and the
-- scores); a change in either adds a new snapshot.
--
-- Sharing (Systems/Telemetry.lua): an export carries the snapshots still in
-- the log, with each player's key, GUID, name, surname and guild replaced by
-- an anonymous ID from RealScoreLog.playerIds (key -> ID; never exported).
-- Once the player confirms they sent it, those snapshots are removed.
local _, ns = ...

local SCHEMA = 1
local MAX_SNAPSHOTS = 3000 -- keeps the saved variables file around 20 MB at most

local lastByKey = {} -- [player key] = index of their latest snapshot
local warnedFull = false

local function Round(value)
    if type(value) ~= "number" then return value end
    return math.floor(value * 100 + 0.5) / 100
end

local function Readable(value)
    return type(value) == "string" and not ns.IsSecret(value) and value ~= "" and value or nil
end

local function ItemString(link)
    return link:match("|H(item:[^|]+)|h") or link
end

-- RealScoreLog, created if needed. nil if it holds a log of another schema.
local function Log()
    if type(RealScoreLog) ~= "table" then
        RealScoreLog = { schema = SCHEMA, items = {}, snapshots = {} }
    end
    if RealScoreLog.schema ~= SCHEMA then return nil end
    return RealScoreLog
end

local function RebuildIndex()
    wipe(lastByKey)
    local log = type(RealScoreLog) == "table" and RealScoreLog.schema == SCHEMA and RealScoreLog
    for i, snapshot in ipairs(log and log.snapshots or {}) do lastByKey[snapshot.key] = i end
end

-- What makes two snapshots of a player the same: gear and talents.
local function Signature(snapshot)
    local parts = {}
    for _, item in ipairs(snapshot.gear) do parts[#parts + 1] = item.slot .. "=" .. item.item end
    for _, talent in ipairs(snapshot.talents) do
        parts[#parts + 1] = tostring(talent.entryID or talent.name) .. ":" .. talent.rank
    end
    return table.concat(parts, ";")
end

local function HasEntries(t)
    return t ~= nil and next(t) ~= nil
end

-- One player's gear, talents and scores from a ns:GetUnitScore result.
-- Reads the unit too, so call right away, while its token still points at them.
-- A new field is only shared once it is added to EXPORTED_FIELDS in
-- Systems/Telemetry.lua (which leaves out anything that identifies a player).
local function Snapshot(key, result, talentList)
    local unit, spec, scan, score, rank = result.unit, result.spec, result.scan, result.score, result.rank
    local now = time()
    local name, realm = ns.Call(UnitName, unit)
    local _, race = ns.Call(UnitRace, unit)
    local guid = Readable(ns.Call(UnitGUID, unit))
    local _, instanceType = ns.Call(IsInInstance)

    local snapshot = {
        key = key, guid = guid, name = Readable(name), realm = Readable(realm),
        level = ns.Num(ns.Call(UnitLevel, unit)), class = spec.class, race = Readable(race),
        sex = ns.Num(ns.Call(UnitSex, unit)), guild = Readable((ns.Call(GetGuildInfo, unit))),
        zone = Readable(ns.Call(GetRealZoneText)), instanceType = Readable(instanceType),
        time = now, lastSeen = now, seen = 1, addon = ns.version,
        tree = spec.tree, specName = spec.name, treePoints = {},
        talents = {}, gear = {},
        realScore = score and score.total or nil, gearScore = result.gearScore, scale = Round(result.scale),
        customWeights = spec.tree and HasEntries(ns.GetWeightOverrides(spec.class, spec.tree)) or nil,
        customTargets = spec.tree and HasEntries(ns.GetMilestoneOverrides(spec.class, spec.tree)) or nil,
    }

    local treeOfGroup = {}
    for i, tree in ipairs(spec.trees or {}) do
        snapshot.treePoints[i] = tree.points
        if tree.groupID then treeOfGroup[tree.groupID] = i end
    end
    for _, talent in ipairs(talentList) do
        snapshot.talents[#snapshot.talents + 1] = {
            name = talent.name, rank = talent.rank, entryID = talent.entryID,
            tree = talent.groupID and treeOfGroup[talent.groupID] or nil,
        }
    end

    for _, item in ipairs(scan.items) do
        local itemString = ItemString(item.link)
        snapshot.gear[#snapshot.gear + 1] = { slot = item.slot, item = itemString, score = Round(item.realScore) }
    end

    if score then
        snapshot.amounts, snapshot.statPoints = {}, {}
        for stat, amount in pairs(score.amounts) do snapshot.amounts[stat] = Round(amount) end
        for stat, points in pairs(score.points) do snapshot.statPoints[stat] = Round(points) end
        if score.hit then
            local cap = score.hit.cap
            snapshot.hitCap = {
                target = Round(cap.target), talents = Round(cap.talents),
                gear = Round(score.hit.amount / cap.scale), pastCap = Round(ns.HitPastCap(score.hit)),
            }
        end
        local unmapped = {}
        for gameKey in pairs(score.unmapped) do unmapped[#unmapped + 1] = gameKey end
        if #unmapped > 0 then
            table.sort(unmapped)
            snapshot.unmapped = unmapped
        end
    end

    if result.talents then
        snapshot.talentHit, snapshot.talentDef = Round(result.talents.HIT), Round(result.talents.DEF)
    end
    if result.talentWeights and #result.talentWeights > 0 then
        snapshot.talentWeights = {}
        for _, change in ipairs(result.talentWeights) do
            snapshot.talentWeights[#snapshot.talentWeights + 1] = {
                name = change.name, rank = change.rank, stat = change.stat, add = Round(change.add),
            }
        end
    end

    if rank then
        snapshot.role, snapshot.stars, snapshot.maxStars = rank.role, rank.stars, rank.max
        snapshot.incomplete = rank.incomplete or nil
        snapshot.talentsUnread = rank.talentsUnread or nil
        snapshot.milestones = {}
        for _, entry in ipairs(rank.milestones) do
            snapshot.milestones[entry.milestone.id] = {
                amount = Round(entry.amount), target = Round(entry.target), done = entry.done,
                unknown = entry.unknown, -- amount nil: their attunements weren't shared
            }
        end
    end
    return snapshot
end

local function StoreItems(log, scan)
    for _, item in ipairs(scan.items) do
        local itemString = ItemString(item.link)
        local stored = log.items[itemString]
        -- Stored before its enchant could be read (older versions didn't wait): store it again.
        if not stored or (item.enchant and not stored.enchant) then
            local stats = {}
            for gameKey, value in pairs(item.baseStats or item.stats) do stats[gameKey] = value end
            local enchant
            if item.enchant then
                enchant = { text = item.enchant.text, stats = {} }
                for gameKey, value in pairs(item.enchant.stats or {}) do enchant.stats[gameKey] = value end
            end
            log.items[itemString] = {
                name = item.link:match("|h%[(.-)%]|h"), itemLevel = item.itemLevel,
                quality = item.quality, equipLoc = item.equipLoc, stats = stats, enchant = enchant,
            }
        end
    end
end

ns:On("OTHER_SCORED", function(key, result, talentList)
    if not ns.db.logInspects then return end
    -- An inspect that returned no gear at all (seen once: a level 60 Mage
    -- with 0 items) says nothing about the player, and would skew tuning.
    if #result.scan.items == 0 then return end
    local log = Log()
    if not log then return end
    local snapshot = Snapshot(key, result, talentList)

    local index = lastByKey[key]
    local previous = index and log.snapshots[index]
    if previous and previous.key == key and Signature(previous) == Signature(snapshot) then
        -- Same gear and talents: keep when they were first seen, update the rest.
        snapshot.time = previous.time
        snapshot.seen = (previous.seen or 1) + 1
        log.snapshots[index] = snapshot
        StoreItems(log, result.scan)
        ns:Debug("Inspect log: " .. tostring(snapshot.name) .. " seen again (" .. snapshot.seen .. "x)")
        return
    end

    if #log.snapshots >= MAX_SNAPSHOTS then
        if not warnedFull then
            warnedFull = true
            ns:Print("|cffff8000The inspect log is full (" .. MAX_SNAPSHOTS .. " snapshots). Share it with"
                .. " /realscore export, or export it with tools/inspect_log_to_sqlite.py, then /realscore log clear.|r")
        end
        return
    end
    StoreItems(log, result.scan)
    log.snapshots[#log.snapshots + 1] = snapshot
    lastByKey[key] = #log.snapshots
    ns:Debug("Inspect log: saved " .. tostring(snapshot.name) .. " (" .. #log.snapshots .. " snapshots)")
end)

ns:On("LOGIN", RebuildIndex)

-- ------------------------------------------------------------
-- For /realscore log
-- ------------------------------------------------------------

-- { snapshots, players, items, first, last } (Unix times), or nil if there is
-- no log; schema is set if the log is of another schema.
function ns.InspectLogStats()
    if type(RealScoreLog) ~= "table" then return nil end
    if RealScoreLog.schema ~= SCHEMA then return { schema = RealScoreLog.schema } end
    local stats = { snapshots = #RealScoreLog.snapshots, players = 0, items = 0 }
    local players = {}
    for _, snapshot in ipairs(RealScoreLog.snapshots) do
        if not players[snapshot.key] then
            players[snapshot.key] = true
            stats.players = stats.players + 1
        end
        stats.first = math.min(stats.first or snapshot.time, snapshot.time)
        stats.last = math.max(stats.last or snapshot.lastSeen, snapshot.lastSeen)
    end
    for _ in pairs(RealScoreLog.items) do stats.items = stats.items + 1 end
    stats.max = MAX_SNAPSHOTS
    return stats
end

function ns.ClearInspectLog()
    RealScoreLog = nil
    warnedFull = false
    wipe(lastByKey)
end

-- Turning the log on: players already in the session's score cache were
-- scored without it, so forget them and they are inspected again on hover.
function ns.SetInspectLog(on)
    ns.db.logInspects = on
    if on then
        Log()
        wipe(ns.scoreCache)
    end
end

-- ------------------------------------------------------------
-- For sharing (Systems/Telemetry.lua)
-- ------------------------------------------------------------

ns.INSPECT_LOG_SCHEMA = SCHEMA

local ID_CHARS = "0123456789abcdefghijklmnopqrstuvwxyz"

-- An anonymous ID for a player key, the same each time while the log lasts,
-- so one player's snapshots stay together across exports.
function ns.InspectLogPlayerId(key)
    local log = Log()
    if not log then return nil end
    log.playerIds = log.playerIds or {}
    local id = log.playerIds[key]
    if not id then
        local chars = {}
        for i = 1, 10 do
            local n = math.random(1, #ID_CHARS)
            chars[i] = ID_CHARS:sub(n, n)
        end
        id = table.concat(chars)
        log.playerIds[key] = id
    end
    return id
end

-- The snapshots and items to share (the log's own tables, not copies), or
-- nil if there is no log of this schema.
function ns.InspectLogForExport()
    local log = type(RealScoreLog) == "table" and RealScoreLog.schema == SCHEMA and RealScoreLog
    if not log then return nil end
    return log.snapshots, log.items
end

-- Removes snapshots that were shared, and the items no other snapshot wears.
-- A snapshot replaced since (the player was seen again) stays, so its update
-- goes into the next export.
function ns.RemoveSharedSnapshots(shared)
    local log = type(RealScoreLog) == "table" and RealScoreLog.schema == SCHEMA and RealScoreLog
    if not log then return end
    local remove = {}
    for _, snapshot in ipairs(shared) do remove[snapshot] = true end
    local kept, used = {}, {}
    for _, snapshot in ipairs(log.snapshots) do
        if not remove[snapshot] then
            kept[#kept + 1] = snapshot
            for _, item in ipairs(snapshot.gear) do used[item.item] = true end
        end
    end
    log.snapshots = kept
    for itemString in pairs(log.items) do
        if not used[itemString] then log.items[itemString] = nil end
    end
    warnedFull = false
    RebuildIndex()
end
