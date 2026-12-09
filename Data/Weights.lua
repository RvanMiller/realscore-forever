-- RealScore: stat weights per class and talent tree.
--
-- Shape: ns.Weights[CLASS_TOKEN][treeIndex] = { [STAT] = weight }
--   CLASS_TOKEN : English class token from UnitClass (e.g. "SHAMAN")
--   treeIndex   : 1-3, the talent tree with the most points, in the order the
--                 game's talent window shows them (confirmed in game for Shaman).
--   STAT        : RealScore stat names (Data/Stats.lua), e.g. STR, SP, HIT
--
-- Units: the value of ONE point of the stat as the game reports it, with the
-- spec's main stat = 1.0 (Strength/Agility for physical specs, spell damage
-- for casters, healing for healers). Percent stats (HIT, CRIT, HASTE, DODGE,
-- PARRY, BLOCK) are reported in tenths of a percent (1.5% hit = 15), so their
-- weights are per 0.1%. DEF is per defense skill point. Stats left out count 0.
--
-- These units only need to hold within one spec: scores are then scaled by
-- what the main stat costs on items (ns.SpecScale in Systems/Score.lua), so
-- equally good gear for two specs scores about the same.
--
-- How items are read (Systems/Score.lua):
--   * For specs that weight HEAL, an item's healing is the larger of its
--     healing and spell damage (Forever's healing gear also carries spell
--     damage, and spell damage also heals). Healers weight HEAL, not SP;
--     DPS casters weight SP, not HEAL.
--   * SP applies to all schools; SP_FIRE etc. only to that school, so a
--     school's weight is roughly the share of the spec's damage it deals.
--   * Weapon DPS counts by slot: MH_DPS, OH_DPS, RANGED_DPS.
--
-- Talents can raise a weight on top of these: see ns.TALENT_WEIGHTS below.
-- Hit counts in full only up to the hit cap: see ns.HIT_PAST_CAP and
-- ns.HIT_SPELL_CAP_SPECS below.
--
-- STARTING VALUES: rough Classic-era estimates. WoW Forever rebalanced
-- talents and itemization (merged hit/crit, new Expertise), so these need
-- tuning with in-game data. EXPERTISE's unit is unconfirmed.
local _, ns = ...

-- Talents that turn part of one stat into another, so the first stat is worth
-- more to whoever has learned them. By class and English talent name:
--   from  : the stat the talent reads (e.g. INT)
--   to    : the stat it gives (e.g. AP)
--   share : how much `to` one point of `from` gives, by rank (rank 1 first)
-- A learned talent adds share x the spec's `to` weight to its `from` weight,
-- so it only matters to specs that weight `to` (Systems/Score.lua).
ns.TALENT_WEIGHTS = {
    SHAMAN = {
        -- New in WoW Forever: attack power equal to 33 / 66 / 100% of your
        -- Intellect. Enhancement usually takes all 3 ranks: 1 Intellect = 1 AP.
        ["Mental Dexterity"] = { from = "INT", to = "AP", share = { 0.33, 0.66, 1.0 } },
    },
}

-- Hit past the hit cap: the share of its weight it keeps, by role
-- (ns.SPEC_ROLES). The cap is the Hit cap milestone's target (Data/Ranks.lua,
-- changeable with /realscore cap), and hit from talents fills it first, so
-- gear hit counts in full only up to what the gear still needs.
--   Past the cap nothing misses more often, so hit there does little. Casters
--   keep a little: landing a key spell (an interrupt, a crowd control) on
--   something that resists more than a boss.
-- A role without a Hit cap milestone (healers) has no cap here either.
ns.HIT_PAST_CAP = { melee = 0, ranged = 0, tank = 0, caster = 0.25 }

-- Specs that also cast damage spells, by class and tree: the share of its
-- weight hit keeps past their cap and up to the caster hit cap (the Hit cap
-- milestone's default caster target, 17%), since hit is one stat in Forever
-- and still helps the spells there. Past the caster cap, ns.HIT_PAST_CAP's
-- share for the role applies.
--   Enhancement Shaman: shocks and Lightning Bolt. Melee is most of its
--   damage, so this is a part of the weight only. A guess, to tune.
ns.HIT_SPELL_CAP_SPECS = {
    SHAMAN = { [2] = 0.3 },
}

-- Each role's main stats (ns.SPEC_ROLES). A spec's main stat is the one of
-- these it weights highest; its item budget (ns.STAT_BUDGET) scales the
-- spec's scores so they compare with other specs' (ns.SpecScale).
ns.ROLE_MAIN_STATS = {
    melee = { "STR", "AGI" }, ranged = { "AGI" }, caster = { "SP" }, healer = { "HEAL" }, tank = { "STA" },
}

-- English talent tree names in tree order, for display when a player's talents
-- can't be read (the game's own names are used when they can).
ns.TREE_NAMES = {
    DRUID   = { "Balance", "Feral Combat", "Restoration" },
    HUNTER  = { "Beast Mastery", "Marksmanship", "Survival" },
    MAGE    = { "Arcane", "Fire", "Frost" },
    PALADIN = { "Holy", "Protection", "Retribution" },
    PRIEST  = { "Discipline", "Holy", "Shadow" },
    ROGUE   = { "Assassination", "Combat", "Subtlety" },
    SHAMAN  = { "Elemental", "Enhancement", "Restoration" },
    WARLOCK = { "Affliction", "Demonology", "Destruction" },
    WARRIOR = { "Arms", "Fury", "Protection" },
}

-- Shared building blocks -------------------------------------------------------

-- Healer base: healing, mana and a little survivability.
local function Healer(overrides)
    local w = { HEAL = 1.0, INT = 0.5, SPI = 0.3, MP5 = 1.8, CRIT = 0.7, STA = 0.1 }
    for k, v in pairs(overrides or {}) do w[k] = v end
    return w
end

-- Caster DPS base: spell damage, hit, crit.
local function Caster(overrides)
    local w = { SP = 1.0, INT = 0.4, SPI = 0.1, MP5 = 0.5, HIT = 1.4, CRIT = 1.0, HASTE = 1.0, STA = 0.1 }
    for k, v in pairs(overrides or {}) do w[k] = v end
    return w
end

-- Tank base: stamina, avoidance, armor.
local function Tank(overrides)
    local w = {
        STA = 1.0, ARMOR = 0.05, DEF = 1.4, DODGE = 1.1, PARRY = 1.0, BLOCK = 0.6, BLOCK_VALUE = 0.3,
        STR = 0.5, AGI = 0.5, HIT = 0.8, EXPERTISE = 0.6, CRIT = 0.3, AP = 0.2, MH_DPS = 1.5, HEALTH = 0.1,
    }
    for k, v in pairs(overrides or {}) do w[k] = v end
    return w
end

ns.Weights = {
    DRUID = {
        -- 1 Balance
        Caster({ SP_ARCANE = 0.5, SP_NATURE = 0.5, SPI = 0.3, MP5 = 0.8 }),
        -- 2 Feral Combat (cat and bear share a tree; weights lean cat with some bear value).
        -- In Forever, form attacks use the weapon: "Paw damage is normalized to always be
        -- Weapon DPS * 1" (Method's Forever Feral guide), so a weapon DPS point is a white
        -- damage point, as for a Warrior's two-hander, and Shred (a share of paw damage)
        -- scales with it too; Claw and Rake add flat damage. Hence MH_DPS below a Warrior's
        -- 3.0-3.5. Strength is 2 AP and Agility 1 AP plus crit (1% per 20) in cat form.
        {
            AGI = 1.0, STR = 0.9, AP = 0.45, FERAL_AP = 0.45, STA = 0.4, ARMOR = 0.02,
            HIT = 1.2, CRIT = 1.1, EXPERTISE = 0.8, HASTE = 0.8, DEF = 0.5, DODGE = 0.8, MH_DPS = 2.5,
        },
        -- 3 Restoration
        Healer({ SPI = 0.6 }),
    },
    HUNTER = {
        -- Attack power (AP) also applies to ranged attacks.
        -- 1 Beast Mastery
        {
            AGI = 1.0, AP = 0.45, RAP = 0.45, STR = 0.05, STA = 0.15, INT = 0.25, SPI = 0.05, MP5 = 0.6,
            HIT = 1.4, RANGED_HIT = 1.4, CRIT = 1.1, HASTE = 1.0, RANGED_DPS = 3.0, MH_DPS = 0.4, OH_DPS = 0.2,
        },
        -- 2 Marksmanship
        {
            AGI = 1.0, AP = 0.45, RAP = 0.45, STR = 0.05, STA = 0.1, INT = 0.25, SPI = 0.05, MP5 = 0.6,
            HIT = 1.4, RANGED_HIT = 1.4, CRIT = 1.2, HASTE = 1.0, RANGED_DPS = 3.5, MH_DPS = 0.4, OH_DPS = 0.2,
        },
        -- 3 Survival
        {
            AGI = 1.0, AP = 0.4, RAP = 0.4, STR = 0.1, STA = 0.15, INT = 0.2, SPI = 0.05, MP5 = 0.5,
            HIT = 1.4, RANGED_HIT = 1.4, CRIT = 1.2, HASTE = 1.0, RANGED_DPS = 3.0, MH_DPS = 0.6, OH_DPS = 0.3,
        },
    },
    MAGE = {
        -- 1 Arcane
        Caster({ SP_ARCANE = 0.5, SP_FROST = 0.3, SP_FIRE = 0.2, INT = 0.55, SPI = 0.3, MP5 = 0.6, HIT = 1.3 }),
        -- 2 Fire
        Caster({ SP_FIRE = 1.0, CRIT = 1.3 }),
        -- 3 Frost
        Caster({ SP_FROST = 1.0 }),
    },
    PALADIN = {
        -- 1 Holy
        Healer({ INT = 0.6, SPI = 0.1, MP5 = 1.6, CRIT = 1.0 }),
        -- 2 Protection (spell damage feeds Holy Shield / Consecration threat)
        Tank({ SP = 0.4, SP_HOLY = 0.4, INT = 0.3, MP5 = 0.6, BLOCK = 0.8, BLOCK_VALUE = 0.4, MH_DPS = 1.0 }),
        -- 3 Retribution
        {
            STR = 1.0, AGI = 0.6, AP = 0.5, STA = 0.1, INT = 0.2, MP5 = 0.3, SP = 0.25, SP_HOLY = 0.25,
            HIT = 1.2, CRIT = 1.2, EXPERTISE = 0.9, HASTE = 0.9, MH_DPS = 3.0,
        },
    },
    PRIEST = {
        -- 1 Discipline
        Healer({ INT = 0.6, SPI = 0.5, CRIT = 0.8 }),
        -- 2 Holy
        Healer({ INT = 0.45, SPI = 0.6, CRIT = 0.8 }),
        -- 3 Shadow
        Caster({ SP_SHADOW = 1.0, INT = 0.3, SPI = 0.2, MP5 = 0.6, CRIT = 0.6, STA = 0.15 }),
    },
    ROGUE = {
        -- 1 Assassination
        {
            AGI = 1.0, STR = 0.55, AP = 0.55, STA = 0.1,
            HIT = 1.5, CRIT = 1.2, EXPERTISE = 1.0, HASTE = 1.0, MH_DPS = 3.0, OH_DPS = 1.8,
        },
        -- 2 Combat. Off hand 0.6 of the main hand, like Fury: both take Dual Wield
        -- Specialization, and Sinister Strike and finishers use the main hand only.
        {
            AGI = 1.0, STR = 0.55, AP = 0.55, STA = 0.1,
            HIT = 1.6, CRIT = 1.1, EXPERTISE = 1.1, HASTE = 1.1, MH_DPS = 3.0, OH_DPS = 1.8,
        },
        -- 3 Subtlety
        {
            AGI = 1.0, STR = 0.55, AP = 0.55, STA = 0.1,
            HIT = 1.4, CRIT = 1.1, EXPERTISE = 0.9, HASTE = 0.9, MH_DPS = 3.5, OH_DPS = 1.6,
        },
    },
    SHAMAN = {
        -- 1 Elemental
        Caster({ SP_NATURE = 0.9, SP_FIRE = 0.15, INT = 0.45, MP5 = 0.9, CRIT = 1.2 }),
        -- 2 Enhancement
        {
            STR = 1.0, AGI = 0.7, AP = 0.5, STA = 0.1, INT = 0.15, MP5 = 0.3, SP = 0.15,
            HIT = 1.3, CRIT = 1.3, EXPERTISE = 1.0, HASTE = 1.0, MH_DPS = 3.0, OH_DPS = 1.5,
        },
        -- 3 Restoration
        Healer({ INT = 0.55, MP5 = 2.0 }),
    },
    WARLOCK = {
        -- 1 Affliction
        Caster({ SP_SHADOW = 1.0, INT = 0.3, STA = 0.3, MP5 = 0.4, HIT = 1.4, CRIT = 0.4, HASTE = 0.9 }),
        -- 2 Demonology
        Caster({ SP_SHADOW = 0.9, SP_FIRE = 0.1, INT = 0.3, STA = 0.4, MP5 = 0.4, CRIT = 0.8, HASTE = 0.9 }),
        -- 3 Destruction
        Caster({ SP_SHADOW = 0.7, SP_FIRE = 0.3, INT = 0.3, STA = 0.25, MP5 = 0.4, CRIT = 1.0, HASTE = 0.9 }),
    },
    WARRIOR = {
        -- 1 Arms
        {
            STR = 1.0, AGI = 0.7, AP = 0.5, STA = 0.1, ARMOR = 0.005,
            HIT = 1.2, CRIT = 1.2, EXPERTISE = 1.0, HASTE = 0.8, MH_DPS = 3.5,
        },
        -- 2 Fury
        {
            STR = 1.0, AGI = 0.75, AP = 0.5, STA = 0.1, ARMOR = 0.005,
            HIT = 1.4, CRIT = 1.3, EXPERTISE = 1.0, HASTE = 1.0, MH_DPS = 3.0, OH_DPS = 1.8,
        },
        -- 3 Protection
        Tank(),
    },
}
