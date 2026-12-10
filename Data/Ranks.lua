-- RealScore: Milestones (called Gear Rank in the code).
--
-- One star for each milestone the player reaches (hit cap, crit immunity,
-- raid attunements, ...). Which milestones count depends on the spec's
-- role, so roles have different numbers of stars: only milestones the role
-- can reach are shown (tanks have the most for now).
--
-- Amounts are totals like the character sheet's: for yourself the game's own
-- number; for other players gear (with enchants) + what their talents add
-- (their buffs can't be seen). Stat targets can be changed per spec in game:
-- /realscore cap [1-3] <name> <value>.
local _, ns = ...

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
--   key     : name typed in /realscore cap (none: the target can't be changed)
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
-- A milestone that isn't a stat total has check(scan, context) instead of
-- stat, scale, talent, base and game (context: see ns.GearRank). It returns
-- amount, target, a list of what is still missing (English labels) or nil,
-- and optionally an info table kept as entry.info; targets then only marks
-- the roles with true. An amount of nil means it can't be known for this
-- player: the milestone shows "unknown", no star.
-- Such milestones also have (English, for /realscore rank details):
--   breakdown(entry, detailed) : how the amount adds up (optional; in place
--                 of the missing list)
--   doneText    : said when nothing is missing
--   missingText : said before the list of what is missing
--   unknownText : why the amount can't be known (optional)
--   showMissing : tooltips list what is missing too (with the details key)
--   usesAttunements : check() reads only context.attunements, so a cached
--                 rank can be checked again when they arrive (ns.UpdateRankAttunements)
--
-- STARTING VALUES:
--   Hit cap 8% melee and ranged, 17% spells: WoW Forever's caps (confirmed by
--     the player; 8% checked on an Enhancement Shaman: 6.6% gear + 2% talents
--     = 8.6% on the sheet). Forever normalized hit chance into one stat, so
--     the same hit total is compared with the caster or the physical cap.
--   Crit immunity 440 defense: Classic's number at level 60 against level 63
--     bosses (300 base + 140). Unconfirmed in Forever.
--   Raid attunements: attuned to every raid in ns.ATTUNEMENTS (below).
--   Healing readiness 85% of the pre-raid set: about the top half of the
--     logged level-60 healers (December 2026). Experimental.

-- Raid attunements, for the Raid attunements milestone. Each:
--   id     : key in attunement tables ({ [id] = true/false })
--   flag   : its bit in shared scores (1, 2, 4, ...). Never change or reuse a
--            flag: other RealScore versions read them.
--   label  : English raid name (translatable in Localization.lua)
--   quests : quest IDs; any one completed means attuned (one per faction)
--   attuneSteps : the Attune addon's step keys ("<attunement>-<step>", from
--            its AttuneData.lua) that mean attuned; any one reported done
--            counts (Systems/AttuneAddon.lua). The turn-in of the same quest
--            and Attune's "End" step.
--   proofItems : item IDs only the attunement quest gives; one worn by an
--            inspected player proves the attunement (Systems/Attunements.lua).
-- Quest IDs from ForeverDungeonJournal's attunement quests (Core/Journal.lua).
ns.ATTUNEMENTS = {
    {
        id = "ONYXIA", flag = 1, label = "Onyxia's Lair",
        quests = {
            6502, -- Drakefire Amulet (Alliance)
            6602, -- Blood of the Black Dragon Champion (Horde)
        },
        attuneSteps = {
            "40-265", "40-270",           -- Alliance (Attune 40): Drakefire Amulet turned in, Attuned
            "30-265", "30-268", "30-270", -- Horde (Attune 30): Blood of the Black Dragon Champion turned in, Rexxar, Attuned
        },
        -- Items only the attunement quest gives: seen on an inspected
        -- player, they prove it (Systems/Attunements.lua).
        proofItems = {
            16309, -- Drakefire Amulet, the reward of both factions' quest
        },
    },
}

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
    {
        -- Experimental: healing over a 5-minute fight, as a percent of a
        -- pre-raid best-in-slot set's (Data/Healing.lua, Systems/Healing.lua).
        id = "HEALING_READY", label = "Healing readiness", suffix = "%",
        targets = { healer = true },
        unknownText = "No reference set for this class.",
        check = function(scan, context) return ns.HealingReadiness(scan, context) end,
        -- How the amount adds up (entry.info from check), for tooltips and /realscore rank.
        breakdown = function(entry, detailed) return ns.HealingReadinessText(entry, detailed) end,
    },
    {
        id = "RAID_ATTUNES", label = "Raid attunements", suffix = " raids",
        targets = { melee = true, ranged = true, caster = true, tank = true, healer = true },
        doneText = "attuned to every raid that needs it",
        missingText = "not attuned yet",
        unknownText = "RealScore or Attune addon not found.",
        showMissing = true,
        usesAttunements = true, -- checked again when attunements arrive after the inspect
        -- context.attunements: { [id] = true/false }, nil when unknown
        -- (another player without RealScore). Any raid unknown: all unknown.
        check = function(_, context)
            local known = context.attunements
            local amount, missing = 0, {}
            for _, attunement in ipairs(ns.ATTUNEMENTS) do
                local done = known and known[attunement.id]
                if done == nil then return nil, #ns.ATTUNEMENTS end
                if done then
                    amount = amount + 1
                else
                    missing[#missing + 1] = attunement.label
                end
            end
            return amount, #ns.ATTUNEMENTS, missing
        end,
    },
}
