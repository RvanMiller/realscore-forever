-- RealScore: the score itself. Converts each item's raw stats into RealScore
-- stats (Data/Stats.lua), then sums stat x weight for the spec (Data/Weights.lua).
--
-- Enchants count (Systems/Gear.lua reads them from tooltip data); item set
-- bonuses don't yet. See docs/SCORING.md.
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
local scaledWeights = setmetatable({}, { __mode = "k" }) -- [weights] = weights x spec scale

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
    wipe(scaledWeights)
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

-- ------------------------------------------------------------
-- Spec scale: makes scores compare across specs. Weights are in each spec's
-- own units (its main stat = 1.0), but equally good gear doesn't give every
-- spec the same total: healing gear carries a lot of healing, tanks get plate
-- armor for free. Scaling by the main stat's item budget (ns.STAT_BUDGET,
-- fitted from inspect logs) puts the specs' scores on one scale, so equally
-- good gear for two specs scores about the same.
-- ------------------------------------------------------------

-- The scale for a spec's scores, and its main stat (ns.ROLE_MAIN_STATS).
-- Uses the weights before talents, the user's own included: raising the
-- main stat's weight scales the rest down instead of inflating the score.
-- Returns 1, nil if the spec has no main stat.
function ns.SpecScale(spec)
    local weights = BaseWeights(spec)
    local candidates = weights and ns.ROLE_MAIN_STATS[ns.SpecRole(spec) or ""]
    local main, best = nil, 0
    for _, stat in ipairs(candidates or {}) do
        local weight = weights[stat] or 0
        if weight > best and ns.STAT_BUDGET[stat] then main, best = stat, weight end
    end
    if not main then return 1, nil end
    return ns.STAT_BUDGET[main] / best, main
end

-- The weights a spec's score uses: ns.GetWeights x ns.SpecScale.
-- Returns weights, the talent changes (ns.TalentWeightChanges, unscaled) and
-- the scale; nil if the spec has no weights.
function ns.GetScoreWeights(spec, learned)
    local weights, changes = ns.GetWeights(spec, learned)
    if not weights then return nil end
    local scale = ns.SpecScale(spec)
    if scale == 1 then return weights, changes, scale end
    local scaled = scaledWeights[weights]
    if not scaled then
        scaled = {}
        for stat, weight in pairs(weights) do scaled[stat] = weight * scale end
        scaledWeights[weights] = scaled
    end
    return scaled, changes, scale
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

-- ------------------------------------------------------------
-- Hit cap: gear hit counts in full up to the spec's hit cap, and past it
-- only ns.HIT_PAST_CAP[role] of its weight (Data/Weights.lua). Specs in
-- ns.HIT_SPELL_CAP_SPECS keep more of it up to the caster hit cap.
-- ------------------------------------------------------------

-- The hit cap for scoring a spec, or nil if its role has no Hit cap milestone.
-- talents: ns:GetTalentBonuses(unit), or nil if unreadable (counts as none).
--   { stats  = { [STAT] = true }  the gear stats that fill the cap
--     target = 8                  the cap, in percent (the milestone's target)
--     talents = 2                 what talents give, in percent
--     scale  = 10                 stat units per percent (items report tenths)
--     room   = 60                 what gear can add before the cap, in stat units
--     keep   = 0                  share of its weight hit past the cap keeps
--   For specs in ns.HIT_SPELL_CAP_SPECS, also:
--     spellTarget = 17            the caster hit cap, in percent
--     spellRoom   = 150           what gear can add before it, in stat units
--     spellKeep   = 0.3           share kept between the two caps }
function ns.ScoreHitCap(spec, talents)
    local list, role = ns.SpecMilestones(spec)
    for _, entry in ipairs(list) do
        local milestone = entry.milestone
        if milestone.id == "HIT_CAP" then
            local stats = { [milestone.stat] = true }
            for _, stat in ipairs(milestone.roleStats and milestone.roleStats[role] or {}) do stats[stat] = true end
            local fromTalents = talents and milestone.talent(talents, role) or 0
            local cap = {
                stats = stats, target = entry.target, talents = fromTalents, scale = milestone.scale,
                room = math.max(0, (entry.target - fromTalents) * milestone.scale),
                keep = ns.HIT_PAST_CAP[role] or 0,
            }
            local spellKeep = (ns.HIT_SPELL_CAP_SPECS[spec.class] or {})[spec.tree]
            local spellTarget = milestone.targets.caster
            if spellKeep and spellTarget and role ~= "caster" then
                cap.spellTarget, cap.spellKeep = spellTarget, spellKeep
                cap.spellRoom = math.max(0, (spellTarget - fromTalents) * milestone.scale)
            end
            return cap
        end
    end
    return nil
end

-- How much of `over` (gear hit past the cap, in stat units) still counts:
-- spellKeep of it up to the caster cap, keep of the rest.
local function KeptPastCap(cap, over)
    if not cap.spellKeep then return cap.keep * over end
    local toSpellCap = math.min(over, math.max(0, cap.spellRoom - cap.room))
    return cap.spellKeep * toSpellCap + cap.keep * (over - toSpellCap)
end

-- What `amount` hit from gear, worth `points` without a cap, is worth with it.
-- Every point of hit loses the same share, so items keep their proportions.
local function CappedHitPoints(cap, amount, points)
    if not cap or amount <= cap.room then return points end
    return points * (cap.room + KeptPastCap(cap, amount - cap.room)) / amount
end

-- An item's points from stats other than capped hit, and its capped hit
-- amount and points (before the cap).
local function SplitItemPoints(stats, weights, cap)
    local other, hitAmount, hitPoints = 0, 0, 0
    for name, value in pairs(stats) do
        local points = value * (weights[name] or 0)
        if cap and cap.stats[name] then
            hitAmount, hitPoints = hitAmount + value, hitPoints + points
        else
            other = other + points
        end
    end
    return other, hitAmount, hitPoints
end

-- How much of a score's gear hit (ScoreGear's result.hit) is past the cap,
-- in percent, or nil if none is.
function ns.HitPastCap(hit)
    if not (hit and hit.cap) or hit.amount <= hit.cap.room then return nil end
    return (hit.amount - hit.cap.room) / hit.cap.scale
end

-- The share of its weight the gear's hit past the cap keeps, over all of it
-- (between keep and spellKeep when part is past the caster cap too).
-- Only for a hit that ns.HitPastCap says is past the cap.
function ns.HitPastCapShare(hit)
    local over = hit.amount - hit.cap.room
    return KeptPastCap(hit.cap, over) / over
end

-- What wearing an item in place of `replaced` (items from a scored scan,
-- possibly none) does to a score result (ns:GetUnitScore). Hit is worth what
-- it adds on top of the rest of the gear, so past the cap it counts less.
-- Returns the item's worth and the replaced items' worth, both unrounded.
-- Items are compared without enchants (an enchant usually doesn't move with
-- the item): the replaced items count their base stats only, and rawStats
-- should be the item's own (ns.GetItemStats). Without enchants on the
-- replaced items, the difference is how much the RealScore would change.
function ns.ScoreItemSwap(result, rawStats, slotID, replaced)
    local weights = result.weights
    local hit = result.score.hit or { amount = 0, points = 0, score = 0 } -- no cap: hit counts as any stat
    local cap = hit.cap
    local other, hitAmount, hitPoints = SplitItemPoints((WeighableStats(rawStats, slotID, weights)), weights, cap)

    -- The gear's hit without the replaced items (enchants included), and
    -- the replaced items' own points without their enchants.
    local restAmount, restPoints = hit.amount, hit.points
    local baseOther, baseHitAmount, baseHitPoints = 0, 0, 0
    for _, item in ipairs(replaced) do
        restAmount = restAmount - item.hitAmount
        restPoints = restPoints - item.hitPoints
        local itemOther, itemHitAmount, itemHitPoints = SplitItemPoints(
            (WeighableStats(item.baseStats or item.stats, item.slot, weights)), weights, cap)
        baseOther = baseOther + itemOther
        baseHitAmount, baseHitPoints = baseHitAmount + itemHitAmount, baseHitPoints + itemHitPoints
    end
    local rest = CappedHitPoints(cap, restAmount, restPoints)
    local value = other + CappedHitPoints(cap, restAmount + hitAmount, restPoints + hitPoints) - rest
    local replacedValue = baseOther + CappedHitPoints(cap, restAmount + baseHitAmount, restPoints + baseHitPoints) - rest
    return value, replacedValue
end

-- Scores a gear scan (from ns:ScanGear) with a weight table and the hit cap
-- (ns.ScoreHitCap, or nil for none). Also stores on each item its own score
-- (item.realScore), and its capped hit: hitAmount, hitPoints (before the cap)
-- and hitScore (its share of the hit points after the cap). Returns:
--   total     : the RealScore (rounded)
--   amounts   : { [stat] = summed amount } for every recognized stat
--   points    : { [stat] = points } for weighted stats: amount x weight, and
--               for capped hit less once past the cap
--   unmapped  : { [gameKey] = true } for stats RealScore does not recognize
--   hit       : with a cap, { cap, amount, points, score }: the gear's capped
--               hit amount, its points before and after the cap
--   base      : the RealScore without enchants (rounded)
--   enchants  : what enchants add: total - base
function ns.ScoreGear(scan, weights, cap)
    local result = { total = 0, amounts = {}, points = {}, unmapped = {} }
    local hit = { cap = cap, amount = 0, points = 0 }
    local itemStats = {}
    for i, item in ipairs(scan.items) do
        local stats, unmapped = WeighableStats(item.stats, item.slot, weights)
        itemStats[i] = stats
        local _, hitAmount, hitPoints = SplitItemPoints(stats, weights, cap)
        item.hitAmount, item.hitPoints = hitAmount, hitPoints
        hit.amount, hit.points = hit.amount + hitAmount, hit.points + hitPoints
        for key in pairs(unmapped or {}) do result.unmapped[key] = true end
    end
    hit.score = CappedHitPoints(cap, hit.amount, hit.points)
    local hitShare = hit.points > 0 and hit.score / hit.points or 1

    for i, item in ipairs(scan.items) do
        item.realScore, item.hitScore = 0, 0
        for name, value in pairs(itemStats[i]) do
            result.amounts[name] = (result.amounts[name] or 0) + value
            local weight = weights[name] or 0
            local points = value * weight
            if cap and cap.stats[name] then
                points = points * hitShare
                item.hitScore = item.hitScore + points
            end
            -- Hit worth nothing past the cap still shows, as 0 points.
            if points ~= 0 or weight ~= 0 then
                result.points[name] = (result.points[name] or 0) + points
                result.total = result.total + points
                item.realScore = item.realScore + points
            end
        end
    end
    result.total = math.floor(result.total + 0.5)
    result.hit = cap and hit or nil

    -- The same gear without enchants. Their hit fills the cap like any other,
    -- so what enchants add is the difference between the two totals.
    local baseOther, baseHitAmount, baseHitPoints = 0, 0, 0
    for _, item in ipairs(scan.items) do
        local other, hitAmount, hitPoints = SplitItemPoints(
            (WeighableStats(item.baseStats or item.stats, item.slot, weights)), weights, cap)
        baseOther = baseOther + other
        baseHitAmount, baseHitPoints = baseHitAmount + hitAmount, baseHitPoints + hitPoints
    end
    result.base = math.floor(baseOther + CappedHitPoints(cap, baseHitAmount, baseHitPoints) + 0.5)
    result.enchants = result.total - result.base
    return result
end

-- A RealScore as text, with what enchants add when `details` is set and they
-- add anything: "669 (631+38)", the enchants' part in green.
function ns.RealScoreText(total, enchants, details)
    if not (details and enchants and enchants ~= 0) then return tostring(total) end
    local sign = enchants > 0 and "+" or "-"
    return total .. " (" .. (total - enchants) .. sign .. "|cff00ff00" .. math.abs(enchants) .. "|r)"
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

-- In WoW Forever, UnitName's second result is the character's surname, not a
-- realm (the inspect log saved name "Lips", realm "Tinyheals").
local interface = select(4, GetBuildInfo())
local IS_FOREVER = type(interface) == "number" and interface >= 16000 and interface < 20000

-- A unit's name in the form addon messages use for their sender (after
-- Ambiguate(sender, "none")) and accept as a whisper target: "First Last"
-- in Forever, the same as the Attune addon's character key; elsewhere
-- "Name", or "Name-Realm" for another realm. nil if hidden.
function ns.UnitNameKey(unit)
    local name, extra = ns.Call(UnitName, unit)
    name = Readable(name)
    if not name then return nil end
    extra = Readable(extra)
    if not extra then return name end
    return name .. (IS_FOREVER and " " or "-") .. extra
end

-- A stable key for a player unit, or nil if it can't be read.
function ns.UnitKey(unit)
    return Readable(ns.Call(UnitGUID, unit)) or ns.UnitNameKey(unit)
end

-- The cached entry for a unit, or nil:
--   { realScore, enchantScore, gearScore, stars, rank, specName, class, tree, time, incomplete, nameKey }
-- enchantScore: the part of realScore that enchants add.
-- rank: the ns.GearRank result (Milestones), for the details in tooltips.
-- nameKey: ns.UnitNameKey, to find the entry when attunements arrive later.
-- class and tree give the role (ns.SpecRole), also when there is no rank.
-- incomplete: some talent descriptions weren't loaded, so stars and rank are
-- left out (they could be too low). RealScore is kept: talent text only moves
-- it when the gear is past the hit cap, and the entry is refreshed soon anyway.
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
        enchantScore = result.score and result.score.enchants or nil,
        gearScore = result.gearScore,
        stars = not incomplete and result.rank and result.rank.stars or nil,
        rank = not incomplete and result.rank or nil,
        specName = spec.name,
        class = spec.class,
        tree = spec.tree,
        time = GetTime(),
        incomplete = incomplete or nil,
        nameKey = ns.UnitNameKey(result.unit),
    }
end

-- A player's attunements arrived after their inspect (shared, or from their
-- Attune addon): update the stars of their cached score.
function ns.UpdateCachedAttunements(nameKey, attunements)
    for _, entry in pairs(ns.scoreCache) do
        if entry.nameKey == nameKey and entry.rank then
            ns.UpdateRankAttunements(entry.rank, attunements)
            entry.stars = entry.rank.stars
        end
    end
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
-- callback(result) with result = { unit, spec, scan, weights, talentWeights, scale, score, gearScore, rank, talents }
-- (rank: ns.GearRank, nil if the spec has no milestones; talents: ns:GetTalentBonuses;
-- weights: already x scale, from ns.GetScoreWeights;
-- talentWeights: what talents added to weights before scaling, from ns.TalentWeightChanges)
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
        local healerTalents = ns:GetHealerTalents(unit, spec.class) -- and this
        -- Every learned talent, only for the inspect log (Systems/Log.lua).
        local talentList = not isPlayer and ns.db.logInspects and ns:GetLearnedTalents(unit) or nil
        if not isPlayer then ns:DoneInspecting() end
        if treeOverride then ns.SetSpecTree(spec, treeOverride) end
        local weights, talentWeights, scale = ns.GetScoreWeights(spec, learned)
        local score = weights and ns.ScoreGear(scan, weights, ns.ScoreHitCap(spec, talents)) or nil
        local gearScore = ns.ScanGearScore(scan, spec.class)
        local level = ns.Num(ns.Call(UnitLevel, unit))
        -- An attunement quest's reward they wear proves the attunement.
        if not isPlayer then ns.NoteAttunementGear(ns.UnitNameKey(unit), scan) end
        local rank = ns.GearRank(spec, scan, {
            talents = talents, isPlayer = isPlayer, level = level and level > 0 and level or nil,
            -- Others' quests can't be read: only what their RealScore or Attune addon shared.
            attunements = isPlayer and ns.GetPlayerAttunements() or ns.GetOtherAttunements(unit),
            healerTalents = healerTalents,
        })
        -- Still unknown: ask their Attune addon, if they have it (once per session).
        if not isPlayer and not ns.GetOtherAttunements(unit) then ns.RequestAttuneSurvey(unit) end
        local result = {
            unit = unit, spec = spec, scan = scan, weights = weights, talentWeights = talentWeights,
            scale = scale, score = score, gearScore = gearScore, rank = rank, talents = talents,
        }
        -- Missing items would make the scores wrong; missing talent text
        -- mostly affects the stars, which CacheResult leaves out. An enchant
        -- still unread after the wait is cached anyway (not caching would
        -- inspect them again on every hover), but kept out of the inspect log.
        if key and not treeOverride and scan.pending == 0 then
            CacheResult(key, result)
            if talentList and scan.enchantsPending == 0 then ns:Fire("OTHER_SCORED", key, result, talentList) end
        end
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
