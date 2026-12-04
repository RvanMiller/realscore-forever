-- RealScore: the score itself. Converts each item's raw stats into RealScore
-- stats (Data/Stats.lua), then sums stat x weight for the spec (Data/Weights.lua).
--
-- Not counted yet: enchants (C_Item.GetItemStats ignores them) and item set
-- bonuses. See PLAN.md.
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
    return stats, unmapped
end

-- The weight table for a spec from ns:GetPlayerSpec(), or nil.
function ns.GetWeights(spec)
    local classWeights = spec and spec.tree and ns.Weights[spec.class]
    return classWeights and classWeights[spec.tree]
end

-- Scores a gear scan (from ns:ScanGear) with a weight table. Returns:
--   total     : the RealScore (rounded)
--   amounts   : { [stat] = summed amount } for every recognized stat
--   points    : { [stat] = amount x weight } for weighted stats
--   unmapped  : { [gameKey] = true } for stats RealScore does not recognize
function ns.ScoreGear(scan, weights)
    local result = { total = 0, amounts = {}, points = {}, unmapped = {} }
    local valuesHealing = (weights.HEAL or 0) > 0
    for _, item in ipairs(scan.items) do
        local stats, unmapped = ns.ItemScoreStats(item.stats, item.slot)
        -- For healers: healing gear also carries spell damage, and spell damage
        -- also heals, so an item's healing is the larger of the two.
        if valuesHealing and stats.SP and (stats.HEAL or 0) < stats.SP then
            stats.HEAL = stats.SP
        end
        for name, value in pairs(stats) do
            result.amounts[name] = (result.amounts[name] or 0) + value
            local points = value * (weights[name] or 0)
            if points ~= 0 then
                result.points[name] = (result.points[name] or 0) + points
                result.total = result.total + points
            end
        end
        for key in pairs(unmapped or {}) do result.unmapped[key] = true end
    end
    result.total = math.floor(result.total + 0.5)
    return result
end

-- Scores a unit's gear for its spec: the player directly, anyone else after
-- inspecting them. treeOverride (1-3, optional) scores as that talent tree.
-- callback(result) with result = { unit, spec, scan, weights, score, gearScore }
-- or { unit, error = "reason" }. score is nil if there is no spec or no weights;
-- gearScore (traditional, item level based) is always set.
function ns:GetUnitScore(unit, treeOverride, callback)
    local isPlayer = ns.IsPlayerUnit(unit)
    if isPlayer then unit = "player" end

    local function ScoreNow()
        ns:ScanGearWhenReady(unit, function(scan)
            local spec = ns:GetUnitSpec(unit)
            if not isPlayer then ns:DoneInspecting() end
            if treeOverride then ns.SetSpecTree(spec, treeOverride) end
            local weights = ns.GetWeights(spec)
            local score = weights and ns.ScoreGear(scan, weights) or nil
            local gearScore = ns.ScanGearScore(scan, spec.class)
            callback({ unit = unit, spec = spec, scan = scan, weights = weights, score = score, gearScore = gearScore })
        end)
    end

    if isPlayer then return ScoreNow() end
    ns:InspectUnit(unit, function(ok, reason)
        if ok then ScoreNow() else callback({ unit = unit, error = reason }) end
    end)
end
