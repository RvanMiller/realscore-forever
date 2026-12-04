-- RealScore: Gear Rank milestones.
--
-- A Gear Rank is 0 to RANK_MAX_STARS stars: one star for each milestone the
-- player's gear reaches (hit cap, crit immunity, ...). Which milestones count
-- depends on the spec's role. Not every role has all its milestones yet; more
-- are added over time, up to RANK_MAX_STARS.
--
-- Amounts are totals like the character sheet's: for yourself the game's own
-- number; for other players gear + what their talents add (enchants and
-- buffs can't be seen there). Each target can be changed per spec in game:
-- /realscore cap [1-3] <name> <value>.
local _, ns = ...

ns.RANK_MAX_STARS = 5

-- Role of each talent tree, in the tree order of ns.TREE_NAMES.
--   melee, ranged, caster : damage dealers
--   tank, healer
-- Feral Combat counts as melee for now (cat and bear share the tree).
ns.SPEC_ROLES = {
    DRUID   = { "caster", "melee", "healer" },
    HUNTER  = { "ranged", "ranged", "ranged" },
    MAGE    = { "caster", "caster", "caster" },
    PALADIN = { "healer", "tank", "melee" },
    PRIEST  = { "healer", "healer", "caster" },
    ROGUE   = { "melee", "melee", "melee" },
    SHAMAN  = { "caster", "melee", "healer" },
    WARLOCK = { "caster", "caster", "caster" },
    WARRIOR = { "melee", "melee", "tank" },
}

ns.ROLE_LABELS = {
    melee = "Melee damage", ranged = "Ranged damage", caster = "Spell damage",
    tank = "Tank", healer = "Healer",
}

-- Milestones, in the order they are shown. Targets are TOTALS, like the
-- character sheet shows: gear + talents (+ a base value). Each milestone:
--   id      : key for saved target changes
--   key     : name typed in /realscore cap
--   label   : English name (translatable in Localization.lua)
--   stat    : RealScore stat summed over the gear (Data/Stats.lua)
--   roleStats : more gear stats that also count, for some roles only (optional)
--   scale   : stat units per shown unit (10 for percent stats, which items
--             report in tenths of a percent: 1.5% hit = 15)
--   suffix  : shown after amounts
--   targets : default target per role, in shown units; roles left out don't
--             have this milestone
--   talent(bonuses, role) : the part talents add (Systems/Talents.lua)
--   base(level)           : a base amount every character has (optional)
--   game(role)            : the player's own total from the game, which also
--                           includes enchants and buffs (optional)
--
-- STARTING VALUES:
--   Hit cap 8% melee and ranged, 17% spells: WoW Forever's caps (confirmed by
--     the player; 8% checked on an Enhancement Shaman: 6.6% gear + 2% talents
--     = 8.6% on the sheet). Forever normalized hit chance into one stat, so
--     the same hit total is compared with the caster or the physical cap.
--   Crit immunity 440 defense: Classic's number at level 60 against level 63
--     bosses (300 base + 140). Unconfirmed in Forever.
ns.MILESTONES = {
    {
        id = "HIT_CAP", key = "hit", label = "Hit cap",
        stat = "HIT", scale = 10, suffix = "%",
        targets = { melee = 8, ranged = 8, tank = 8, caster = 17 },
        roleStats = { ranged = { "RANGED_HIT" } }, -- hit for ranged attacks only counts for Hunters
        talent = function(bonuses) return bonuses.HIT end,
        game = function()
            -- Hit is one stat in Forever: take the larger of the melee and spell
            -- readings (percent expected; anything else is ignored).
            local best
            for _, fn in ipairs({ GetHitModifier, GetSpellHitModifier }) do
                local hit = ns.Num(ns.Call(fn))
                if hit and hit <= 100 and (not best or hit > best) then best = hit end
            end
            return best
        end,
    },
    {
        id = "CRIT_IMMUNE", key = "defense", label = "Crit immunity",
        stat = "DEF", scale = 1, suffix = " defense",
        targets = { tank = 440 },
        talent = function(bonuses) return bonuses.DEF end,
        base = function(level) return level * 5 end, -- defense skill of the level
        game = function()
            local base, bonus = ns.Call(UnitDefense, "player")
            base = ns.Num(base)
            return base and (base + (ns.Num(bonus) or 0)) or nil
        end,
    },
}
