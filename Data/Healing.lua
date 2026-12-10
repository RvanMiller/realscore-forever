-- RealScore: numbers for the Healing readiness milestone (experimental).
--
-- The milestone compares how much a healer's gear lets them heal over a boss
-- fight with what a best-in-slot pre-raid set gives (Systems/Healing.lua):
--
--   mana    = (mana without gear + 15 x Intellect) + (MP5 + Spirit regen while
--             casting) x fight length / 5 s + consumables
--   casts   = min(fight length / cast time, mana / spell cost)
--   healing = casts x (the spell's heal + coefficient x healing power)
--
-- Over 5 minutes every healer runs out of mana before time, so healing is
-- mana x healing per mana: Intellect, MP5 and Spirit (the mana) and healing
-- power (the heal per cast) all count, in the game's own terms.
--
-- STARTING VALUES, to confirm in game (/realscore diag healer):
--   Spells, base mana and base Spirit: Classic level 60 values, a mana-
--   efficient rank of the spell healers cast most in raids. Only the heal and
--   coefficient change the percent while mana runs out first.
--   Spirit regen: WoW Forever's out-of-combat MP5 is 0.625 x Spirit + 31.25,
--   and the talents below keep part of it while casting (a player's
--   measurements on the Blizzard forums, December 2026; every logged healer
--   has their class's talent).
-- Keep these in step with tools/healer_reference.py, which picks the
-- reference sets with the same model.
local _, ns = ...

ns.HEALER_MODEL = {
    fightSeconds = 300,
    manaPerIntellect = 15,
    spiritRegenPerSpirit = 0.625, -- out-of-combat MP5 per point of Spirit
    spiritRegenBase = 31.25,
    externalMana = 5700,          -- 2 Major Mana Potions (2 x 2250) + 1 Dark Rune (1200)
    target = 85,                  -- percent of the pre-raid set for the star
}

-- Per healer class:
--   mana    : mana with no gear (base mana + base Intellect), level 60
--   spirit  : Spirit with no gear
--   spell   : the heal cast all fight: name, spellID (the rank), heal (average,
--             all targets), coefficient (of healing power), cost, cast (seconds,
--             with the usual talents)
ns.HEALER_CLASSES = {
    PRIEST = {
        mana = 2956, spirit = 130,
        -- Greater Heal rank 1: 899-1013, 3/3.5 coefficient; Improved Healing -15% mana, Divine Fury 2.5 s.
        spell = { name = "Greater Heal", spellID = 2060, heal = 956, coefficient = 0.857, cost = 315, cast = 2.5 },
    },
    DRUID = {
        mana = 2614, spirit = 120,
        -- Healing Touch rank 7 (estimate); Naturalist 3 s, Tranquil Spirit -10% mana.
        spell = { name = "Healing Touch", spellID = 8903, heal = 1100, coefficient = 1.0, cost = 360, cast = 3.0 },
    },
    SHAMAN = {
        mana = 2535, spirit = 110,
        -- Chain Heal rank 1 on three targets (100% + 50% + 25%): 344 x 1.75, 2.5/3.5 x 1.75.
        spell = { name = "Chain Heal", spellID = 1064, heal = 602, coefficient = 1.25, cost = 260, cast = 2.5 },
    },
    PALADIN = {
        mana = 2582, spirit = 95,
        -- Flash of Light rank 6: 343-386, 1.5/3.5 coefficient.
        spell = { name = "Flash of Light", spellID = 19943, heal = 365, coefficient = 0.429, cost = 140, cast = 1.5 },
    },
}

-- Talents the model uses, by English name, each with what one rank gives:
--   regen      : share of out-of-combat Spirit regen kept while casting
--   mana       : maximum mana (share)
--   intellect  : Intellect from gear (share)
--   spirit     : Spirit (share)
--   spiritHeal : healing power per point of Spirit
-- typical: the ranks every logged healer of the class had, assumed when
-- another player's talents can't be read.
ns.HEALER_TALENTS = {
    PRIEST = {
        ["Meditation"] = { regen = 0.5 / 3 },          -- 50% at 3 ranks (Forever)
        ["Mental Strength"] = { mana = 0.02 },          -- 10% at 5 ranks
        ["Spiritual Guidance"] = { spiritHeal = 0.05 }, -- 25% of Spirit at 5 ranks (Forever)
    },
    DRUID = {
        ["Reflection"] = { regen = 0.5 / 3 },           -- 50% at 3 ranks (Forever)
        ["Living Spirit"] = { spirit = 0.05 },          -- 15% at 3 ranks
    },
    SHAMAN = {
        ["Mindfulness"] = { regen = 0.5 / 3 },          -- 50% at 3 ranks (new in Forever)
    },
    PALADIN = {
        ["Reverence"] = { regen = 0.3 / 2 },            -- 30% at 2 ranks (new in Forever)
        ["Divine Intellect"] = { intellect = 0.02 },    -- 10% at 5 ranks
    },
}

ns.HEALER_TYPICAL_TALENTS = {
    PRIEST = { ["Meditation"] = 3, ["Mental Strength"] = 5, ["Spiritual Guidance"] = 5 },
    DRUID = { ["Reflection"] = 3, ["Living Spirit"] = 3 },
    SHAMAN = { ["Mindfulness"] = 3 },
    PALADIN = { ["Reverence"] = 2, ["Divine Intellect"] = 5 },
}

-- The reference sets' gear totals (items' own stats, no enchants; healing is
-- the larger of an item's healing and spell damage), from
-- tools/healer_reference.py over the inspect logs (December 2026).
--   preRaid : the best of what timesaver.gg, MythicSim and ConquestCapped
--             recommend. Items with no stats in the logs yet are left out
--             (mostly WoW Forever's crafted sets), so these can still rise.
--   raid    : the same with Barrow Deeps, Hyjal Summit and Onyxia's Lair items
--             known so far. Provisional: raid loot shows only once looted.
ns.HEALER_REFERENCES = {
    PRIEST = {
        preRaid = { HEAL = 531, INT = 167, SPI = 139, MP5 = 19 },
        -- Devout Crown 16693, Animated Chain Necklace 18723, Devout Mantle 16695, Hide of the Wild 18510,
        -- Truefaith Vestments 14154, Virtuous Bracers 226949, Virtuous Mitts 226950, Virtuous Belt 226948,
        -- Padre's Trousers 18386, Virtuous Sandals 226952, Band of Mending 22334, Emerald Flame Ring 18395,
        -- Mindtap Talisman 18371, Serenity Field 272439, Gift of the Elven Magi 13360, Penelope's Rose 15805,
        -- Wand of Eternal Light 22254
        raid = { HEAL = 574, INT = 175, SPI = 156, MP5 = 17 },
        -- Devout Crown 16693, Animated Chain Necklace 18723, Devout Mantle 16695, Hide of the Wild 18510,
        -- Truefaith Vestments 14154, Moonwake Bands 278210, Virtuous Mitts 226950, Stagspeaker Sash 279491,
        -- Padre's Trousers 18386, Virtuous Sandals 226952, Votive Ring 278519, Band of Mending 22334,
        -- Mindtap Talisman 18371, Serenity Field 272439, Gallowsbough 278664, Wand of Eternal Light 22254
    },
    DRUID = {
        preRaid = { HEAL = 522, INT = 132, SPI = 201, MP5 = 8 },
        -- Living Crown 252561, Animated Chain Necklace 18723, Feralheart Mantle 226785, Hide of the Wild 18510,
        -- Embrace of the Wind Serpent 12462, Bleak Howler Armguards 13208, Feralheart Gauntlets 226784,
        -- Caretaker's Cord 272398, Devout Skirt 16694, Feralheart Sandals 226781, Emerald Flame Ring 18395,
        -- Ring of Nature's Cycles 275740, Mindtap Talisman 18371, Serenity Field 272439,
        -- Gift of the Elven Magi 13360, Penelope's Rose 15805, Idol of Rejuvenation 22398
        raid = { HEAL = 567, INT = 139, SPI = 214, MP5 = 8 },
        -- Living Crown 252561, Animated Chain Necklace 18723, Sunken Spaulders 278442, Hide of the Wild 18510,
        -- Embrace of the Wind Serpent 12462, Bleak Howler Armguards 13208, Feralheart Gauntlets 226784,
        -- Stagspeaker Sash 279491, Devout Skirt 16694, Feralheart Sandals 226781, Votive Ring 278519,
        -- Ring of Nature's Cycles 275740, Mindtap Talisman 18371, Serenity Field 272439, Gallowsbough 278664,
        -- Idol of Rejuvenation 22398
    },
    SHAMAN = {
        preRaid = { HEAL = 602, INT = 168, SPI = 92, MP5 = 10 },
        -- Living Crown 252561, Animated Chain Necklace 18723, Wildheart Spaulders 16718, Hide of the Wild 18510,
        -- Robes of the Exalted 13346, Loomguard Armbraces 13969, Harmonious Gauntlets 18527, Eyestalk Cord 18391,
        -- Padre's Trousers 18386, Boots of the Full Moon 18507, Fordring's Seal 16058, Emerald Flame Ring 18395,
        -- Serenity Field 272439, Second Wind 11819, Glowing Brightwood Staff 812
        raid = { HEAL = 654, INT = 144, SPI = 165, MP5 = 7 },
        -- Living Crown 252561, Animated Chain Necklace 18723, Sunken Spaulders 278442, Hide of the Wild 18510,
        -- Gloomhide Chestguard 278422, Spiritbound Wristguards 278257, Harmonious Gauntlets 18527,
        -- Stagspeaker Sash 279491, Padre's Trousers 18386, Boots of the Full Moon 18507, Votive Ring 278519,
        -- Fordring's Seal 16058, Serenity Field 272439, Second Wind 11819, Gallowsbough 278664
    },
    PALADIN = {
        preRaid = { HEAL = 531, INT = 155, SPI = 62, MP5 = 34 },
        -- Living Crown 252561, Tooth of Gnarr 13141, Mantle of the Timbermaw 19050, Hide of the Wild 18510,
        -- Soulforge Breastplate 226973, Loomguard Armbraces 13969, Harmonious Gauntlets 18527, Eyestalk Cord 18391,
        -- Padre's Trousers 18386, Soulforge Treads 226983, Fordring's Seal 16058, Emerald Flame Ring 18395,
        -- Burst of Knowledge 11832, Mindtap Talisman 18371, Masterwork Crimson Hammer 276404,
        -- Lei of the Lifegiver 19312, Libram of Economy 272436
        raid = { HEAL = 613, INT = 152, SPI = 142, MP5 = 34 },
        -- Crystalheart Skullcap 278914, Tooth of Gnarr 13141, Patient Terror Pauldrons 278425,
        -- Hide of the Wild 18510, Gloomhide Chestguard 278422, Loomguard Armbraces 13969,
        -- Harmonious Gauntlets 18527, Stagspeaker Sash 279491, Padre's Trousers 18386, Soulforge Treads 226983,
        -- Votive Ring 278519, Fordring's Seal 16058, Burst of Knowledge 11832, Mindtap Talisman 18371,
        -- Matron's Call 278551, Lei of the Lifegiver 19312, Libram of Economy 272436
    },
}
