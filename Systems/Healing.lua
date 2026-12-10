-- RealScore: the Healing readiness milestone (experimental).
--
-- How much a healer's gear lets them heal over a 5-minute boss fight,
-- compared with a best-in-slot pre-raid set for their class; the star comes
-- at ns.HEALER_MODEL.target percent of it. The model and its numbers are in
-- Data/Healing.lua; docs/SCORING.md explains them.
--
-- Gear counts with the items' own stats, no enchants, like the reference
-- sets. Talents are the player's own (Systems/Talents.lua reads them by
-- name); when they can't be read, the class's usual ones are assumed.
local _, ns = ...
local L = ns.L

-- A gear scan's totals for the model: { HEAL, INT, SPI, MP5 }. An item's
-- healing is the larger of its healing and spell damage, as in its RealScore.
function ns.HealerGearTotals(scan)
    local totals = { HEAL = 0, INT = 0, SPI = 0, MP5 = 0 }
    for _, item in ipairs(scan.items) do
        local stats = ns.ItemScoreStats(item.baseStats or item.stats, item.slot)
        totals.HEAL = totals.HEAL + math.max(stats.HEAL or 0, stats.SP or 0)
        totals.INT = totals.INT + (stats.INT or 0)
        totals.SPI = totals.SPI + (stats.SPI or 0)
        totals.MP5 = totals.MP5 + (stats.MP5 or 0)
    end
    return totals
end

-- What a class's learned talents ({ [name] = rank }) do in the model.
local function TalentEffects(class, talents)
    local effects = { regen = 0, mana = 0, intellect = 0, spirit = 0, spiritHeal = 0 }
    local defined = ns.HEALER_TALENTS[class] or {}
    for name, rank in pairs(talents or {}) do
        for key, perRank in pairs(defined[name] or {}) do
            effects[key] = effects[key] + perRank * rank
        end
    end
    return effects
end

-- Healing over the fight for a healer class with talents ({ [name] = rank })
-- and gear totals ({ HEAL, INT, SPI, MP5 }), or nil for a class the model
-- doesn't know. Also returns how it adds up:
--   { pool, regen, mana, power, casts, perCast }  (regen in MP5)
function ns.HealerFightHealing(class, talents, gear)
    local model, constants = ns.HEALER_MODEL, ns.HEALER_CLASSES[class]
    if not constants then return nil end
    local effects = TalentEffects(class, talents)
    local spell = constants.spell
    local spirit = (constants.spirit + gear.SPI) * (1 + effects.spirit)
    local pool = (constants.mana + model.manaPerIntellect * gear.INT * (1 + effects.intellect)) * (1 + effects.mana)
    local regen = gear.MP5 + effects.regen * (model.spiritRegenPerSpirit * spirit + model.spiritRegenBase)
    local mana = pool + regen * model.fightSeconds / 5 + model.externalMana
    local power = gear.HEAL + effects.spiritHeal * spirit
    local perCast = spell.heal + spell.coefficient * power
    local casts = math.min(model.fightSeconds / spell.cast, mana / spell.cost)
    return casts * perCast, {
        pool = pool, regen = regen, mana = mana, power = power, casts = casts, perCast = perCast,
    }
end

-- The talents the model uses for a unit: its own (context.healerTalents, from
-- ns:GetHealerTalents), or the class's usual ones when they couldn't be read
-- or none were found (non-English clients can't match the names).
-- Returns talents and whether they were assumed.
local function ModelTalents(class, learned)
    if learned and next(learned) then return learned, false end
    return ns.HEALER_TYPICAL_TALENTS[class] or {}, true
end

-- The Healing readiness milestone's check (Data/Ranks.lua): the gear's
-- healing over the fight as a percent of the pre-raid reference set's.
-- Returns amount (percent, one decimal), target, nil (nothing "missing"), and
-- info = { healing, preRaid, raid, raidPercent, gear, talentsAssumed, details }.
-- amount is nil for a class without reference sets.
function ns.HealingReadiness(scan, context)
    local class = context.class
    local reference = class and ns.HEALER_REFERENCES[class]
    local target = ns.HEALER_MODEL.target
    if not (reference and scan) then return nil, target end
    local talents, assumed = ModelTalents(class, context.healerTalents)
    local gear = ns.HealerGearTotals(scan)
    local healing, details = ns.HealerFightHealing(class, talents, gear)
    local preRaid = ns.HealerFightHealing(class, talents, reference.preRaid)
    local raid = ns.HealerFightHealing(class, talents, reference.raid)
    local function Percent(value) return math.floor(value * 1000 + 0.5) / 10 end
    return Percent(healing / preRaid), target, nil, {
        healing = healing, preRaid = preRaid, raid = raid, raidPercent = Percent(healing / raid),
        gear = gear, talentsAssumed = assumed or nil, details = details,
    }
end

-- "74k" style for big healing numbers.
local function Thousands(value)
    return string.format("%.1fk", value / 1000)
end

-- How a Healing readiness entry adds up, for tooltips and /realscore rank:
-- "74.2k healing in 5 min (pre-raid set 87.9k); 81% of the raid set".
-- detailed: also the gear's totals and the fight's mana.
function ns.HealingReadinessText(entry, detailed)
    local info = entry.info
    if not info then return nil end
    local text = string.format("%s %s (%s %s); %s%% %s",
        Thousands(info.healing), L["healing in 5 min"], L["pre-raid set"], Thousands(info.preRaid),
        ns.FormatNumber(info.raidPercent), L["of the raid set"])
    if detailed then
        local gear, details = info.gear, info.details
        text = text .. string.format(". Gear: healing %d, Intellect %d, Spirit %d, MP5 %d; mana %d + %s MP5 while casting",
            gear.HEAL, gear.INT, gear.SPI, gear.MP5, math.floor(details.pool + 0.5),
            ns.FormatNumber(math.floor(details.regen * 10 + 0.5) / 10))
    end
    if info.talentsAssumed then text = text .. " (" .. L["usual talents assumed"] .. ")" end
    return text
end
