-- RealScore: the score itself. Converts each item's raw stats into RealScore
-- stats (Data/Stats.lua), then sums stat x weight for the spec (Data/Weights.lua).
--
-- Not counted yet: enchants (C_Item.GetItemStats ignores them) and item set
-- bonuses. See docs/SCORING.md.
local _, ns = ...

local DPS_BY_SLOT = { [16] = "MH_DPS", [17] = "OH_DPS", [18] = "RANGED_DPS" }

-- Converts one item's raw stats ({ [gameKey] = value }) into RealScore stats.
-- Returns stats, plus a set of game keys it did not recognize (or nil).
function ns.ItemScoreStats(rawStats, slotID)
    local stats, unmapped = {}, nil
    for key, value in pairs(rawStats) do
        local name = ns.StatName(key)
        if name == "DPS" then name = DPS_BY_SLOT[slotID] end
        if name then
            -- One stat can be reported under several keys (e.g. melee and spell
            -- hit, which WoW Forever merged into one stat): count it once.
            if not stats[name] or value > stats[name] then stats[name] = value end
        else
            unmapped = unmapped or {}
            unmapped[key] = true
        end
    end
    -- RANGED_HIT is hit for ranged attacks only. If an item also reports
    -- normal hit, keep only the extra so the two can be added up without
    -- counting the same hit twice (Hunters add both; everyone else uses HIT).
    if stats.RANGED_HIT and stats.HIT then
        local extra = stats.RANGED_HIT - stats.HIT
        stats.RANGED_HIT = extra > 0 and extra or nil
    end
    return stats, unmapped
end

-- ------------------------------------------------------------
-- Weights: the defaults (Data/Weights.lua) with the user's own values
-- (RealScoreDB.weightOverrides[CLASS][tree][STAT]) on top.
-- ------------------------------------------------------------

local mergedWeights = {} -- [CLASS .. tree] = merged table

-- The user's weight overrides for a class/tree, or nil. create = make the table.
function ns.GetWeightOverrides(class, tree, create)
    local all = ns.db.weightOverrides
    if not all then
        if not create then return nil end
        all = {}
        ns.db.weightOverrides = all
    end
    if not all[class] then
        if not create then return nil end
        all[class] = {}
    end
    if not all[class][tree] then
        if not create then return nil end
        all[class][tree] = {}
    end
    return all[class][tree]
end

-- Call after changing overrides: rebuilds weights and rescores.
function ns.WeightsChanged()
    wipe(mergedWeights)
    wipe(ns.scoreCache) -- others' cached scores used the old weights
    ns:RefreshPlayerScore()
    ns:Fire("SETTINGS_CHANGED")
end

-- The defaults and the user's overrides for a spec, or nil.
local function BaseWeights(spec)
    local classWeights = spec and spec.tree and ns.Weights[spec.class]
    local defaults = classWeights and classWeights[spec.tree]
    if not defaults then return nil end
    local overrides = ns.GetWeightOverrides(spec.class, spec.tree)
    if not overrides or not next(overrides) then return defaults end

    local cacheKey = spec.class .. spec.tree
    if not mergedWeights[cacheKey] then
        local merged = {}
        for stat, weight in pairs(defaults) do merged[stat] = weight end
        for stat, weight in pairs(overrides) do merged[stat] = weight end
        mergedWeights[cacheKey] = merged
    end
    return mergedWeights[cacheKey]
end

-- What learned talents ({ [name] = rank }, from ns:GetWeightTalents) add to a
-- class's weights (ns.TALENT_WEIGHTS), sorted by talent name:
--   { { name, rank, stat, add }, ... }   only talents that change something
function ns.TalentWeightChanges(class, weights, learned)
    local changes = {}
    local defined = ns.TALENT_WEIGHTS[class]
    if not (defined and learned) then return changes end
    for name, rank in pairs(learned) do
        local talent = defined[name]
        local share = talent and talent.share[math.min(rank, #talent.share)]
        local add = share and share * (weights[talent.to] or 0) or 0
        if add > 0 then
            changes[#changes + 1] = { name = name, rank = rank, stat = talent.from, add = add }
        end
    end
    table.sort(changes, function(a, b) return a.name < b.name end)
    return changes
end

-- The weight table for a spec from ns:GetUnitSpec(), or nil. learned
-- (optional, from ns:GetWeightTalents) adds what those talents are worth.
-- Returns weights, and the list from ns.TalentWeightChanges.
function ns.GetWeights(spec, learned)
    local base = BaseWeights(spec)
    if not base then return nil end
    local changes = ns.TalentWeightChanges(spec.class, base, learned)
    if #changes == 0 then return base, changes end

    local keyParts = { spec.class, spec.tree }
    for _, change in ipairs(changes) do keyParts[#keyParts + 1] = change.name .. "=" .. change.rank end
    local cacheKey = table.concat(keyParts, ":")
    if not mergedWeights[cacheKey] then
        local weights = {}
        for stat, weight in pairs(base) do weights[stat] = weight end
        for _, change in ipairs(changes) do
            weights[change.stat] = (weights[change.stat] or 0) + change.add
        end
        mergedWeights[cacheKey] = weights
    end
    return mergedWeights[cacheKey], changes
end

-- RealScore stats of one item, ready to weigh (applies the healer rule).
local function WeighableStats(rawStats, slotID, weights)
    local stats, unmapped = ns.ItemScoreStats(rawStats, slotID)
    -- For healers: healing gear also carries spell damage, and spell damage
    -- also heals, so an item's healing is the larger of the two.
    if (weights.HEAL or 0) > 0 and stats.SP and (stats.HEAL or 0) < stats.SP then
        stats.HEAL = stats.SP
    end
    return stats, unmapped
end

-- RealScore of a single item (unrounded): raw stats from ns.GetItemStats,
-- the slot it goes in (for weapon DPS), and a weight table.
function ns.ScoreItem(rawStats, slotID, weights)
    local total = 0
    for name, value in pairs((WeighableStats(rawStats, slotID, weights))) do
        total = total + value * (weights[name] or 0)
    end
    return total
end

-- Scores a gear scan (from ns:ScanGear) with a weight table. Also stores each
-- item's own score as item.realScore. Returns:
--   total     : the RealScore (rounded)
--   amounts   : { [stat] = summed amount } for every recognized stat
--   points    : { [stat] = amount x weight } for weighted stats
--   unmapped  : { [gameKey] = true } for stats RealScore does not recognize
function ns.ScoreGear(scan, weights)
    local result = { total = 0, amounts = {}, points = {}, unmapped = {} }
    for _, item in ipairs(scan.items) do
        local stats, unmapped = WeighableStats(item.stats, item.slot, weights)
        item.realScore = 0
        for name, value in pairs(stats) do
            result.amounts[name] = (result.amounts[name] or 0) + value
            local points = value * (weights[name] or 0)
            if points ~= 0 then
                result.points[name] = (result.points[name] or 0) + points
                result.total = result.total + points
                item.realScore = item.realScore + points
            end
        end
        for key in pairs(unmapped or {}) do result.unmapped[key] = true end
    end
    result.total = math.floor(result.total + 0.5)
    return result
end

-- ------------------------------------------------------------
-- Other players' scores, kept for this session so tooltips can show them.
-- Keyed by GUID, or by name if the GUID is hidden; players whose GUID and
-- name are both secret can't be cached.
-- ------------------------------------------------------------

ns.scoreCache = {}

local function Readable(value)
    return type(value) == "string" and not ns.IsSecret(value) and value ~= "" and value or nil
end

-- A unit's name as "Name", or "Name-Realm" for another realm: the same form
-- as Ambiguate(sender, "none") gives for addon message senders. nil if hidden.
function ns.UnitNameKey(unit)
    local name, realm = ns.Call(UnitName, unit)
    name = Readable(name)
    if not name then return nil end
    realm = Readable(realm)
    return realm and (name .. "-" .. realm) or name
end

-- A stable key for a player unit, or nil if it can't be read.
function ns.UnitKey(unit)
    return Readable(ns.Call(UnitGUID, unit)) or ns.UnitNameKey(unit)
end

-- The cached entry for a unit, or nil:
--   { realScore, gearScore, stars, rank, specName, class, tree, time, incomplete }
-- rank: the ns.GearRank result (Milestones), for the details in tooltips.
-- class and tree give the role (ns.SpecRole), also when there is no rank.
-- incomplete: some talent descriptions weren't loaded, so stars and rank are
-- left out (they could be too low); the scores themselves don't use talent descriptions.
function ns.GetCachedScore(unit)
    local key = ns.UnitKey(unit)
    return key and ns.scoreCache[key] or nil
end

local function CacheResult(key, result)
    local spec = result.spec
    local previous = ns.scoreCache[key]
    -- Missing talent text a second time in a row: it may never load (an empty
    -- description), so take these stars rather than re-inspecting forever.
    local incomplete = result.rank and result.rank.incomplete
        and not (previous and previous.incomplete) or false
    ns.scoreCache[key] = {
        realScore = result.score and result.score.total or nil,
        gearScore = result.gearScore,
        stars = not incomplete and result.rank and result.rank.stars or nil,
        rank = not incomplete and result.rank or nil,
        specName = spec.name,
        class = spec.class,
        tree = spec.tree,
        time = GetTime(),
        incomplete = incomplete or nil,
    }
end

-- Talent descriptions of another class are often not loaded the first time
-- they are read; they are requested then, and usually arrive within moments.
local TALENT_INTERVAL = 0.1
local TALENT_TRIES = 15

-- Calls callback(talents) with ns:GetTalentBonuses(unit), waiting up to
-- ~1.5 seconds for unloaded descriptions. Call while the inspect data is held.
local function ReadTalentsWhenReady(unit, callback)
    ns.Retry(function(isLastTry)
        local talents = ns:GetTalentBonuses(unit)
        if not talents or talents.unloaded == 0 or isLastTry or ns:InspectInterrupted() then
            callback(talents)
            return true
        end
    end, TALENT_TRIES, TALENT_INTERVAL)
end

-- Scores a unit's gear for its spec: the player directly, anyone else after
-- inspecting them. treeOverride (1-3, optional) scores as that talent tree.
-- callback(result) with result = { unit, spec, scan, weights, talentWeights, score, gearScore, rank, talents }
-- (rank: ns.GearRank, nil if the spec has no milestones; talents: ns:GetTalentBonuses;
-- talentWeights: what talents added to weights, from ns.TalentWeightChanges)
-- or { unit, error = "reason" }. score is nil if there is no spec or no weights;
-- gearScore (traditional, item level based) is always set.
function ns:GetUnitScore(unit, treeOverride, callback)
    local isPlayer = ns.IsPlayerUnit(unit)
    if isPlayer then unit = "player" end
    -- Who the unit token points at now; "mouseover" or "target" can change
    -- to someone else while the inspect and item loading are running.
    local key = not isPlayer and ns.UnitKey(unit) or nil

    local function Score(scan, talents)
        if key and ns.UnitKey(unit) ~= key then
            ns:DoneInspecting()
            return callback({ unit = unit, error = "the selected player changed before the inspect finished" })
        end
        if not isPlayer and ns:InspectInterrupted() then
            ns:DoneInspecting()
            return callback({ unit = unit, error = "the game or another addon started an inspect while the gear was loading" })
        end
        local spec = ns:GetUnitSpec(unit) -- needs the inspect data too
        local learned = ns:GetWeightTalents(unit, spec.class) -- this too
        if not isPlayer then ns:DoneInspecting() end
        if treeOverride then ns.SetSpecTree(spec, treeOverride) end
        local weights, talentWeights = ns.GetWeights(spec, learned)
        local score = weights and ns.ScoreGear(scan, weights) or nil
        local gearScore = ns.ScanGearScore(scan, spec.class)
        local level = ns.Num(ns.Call(UnitLevel, unit))
        local rank = ns.GearRank(spec, scan, {
            talents = talents, isPlayer = isPlayer, level = level and level > 0 and level or nil,
        })
        local result = {
            unit = unit, spec = spec, scan = scan, weights = weights, talentWeights = talentWeights,
            score = score, gearScore = gearScore, rank = rank, talents = talents,
        }
        -- Missing items would make the scores wrong; missing talent text
        -- only affects the stars, which CacheResult leaves out.
        if key and not treeOverride and scan.pending == 0 then CacheResult(key, result) end
        callback(result)
    end

    local function ScoreNow()
        ns:ScanGearWhenReady(unit, function(scan)
            if isPlayer then
                -- Your own rank uses the game's totals; Player.lua retries for the rest.
                return Score(scan, ns:GetTalentBonuses(unit))
            end
            ReadTalentsWhenReady(unit, function(talents) Score(scan, talents) end)
        end)
    end

    if isPlayer then return ScoreNow() end
    ns:InspectUnit(unit, function(ok, reason)
        if ok then ScoreNow() else callback({ unit = unit, error = reason }) end
    end)
end
