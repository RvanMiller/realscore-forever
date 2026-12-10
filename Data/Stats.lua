-- RealScore: stat keys (as returned by C_Item.GetItemStats) and how to show them.
local _, ns = ...

-- Display order. Keys not listed here are shown after these, alphabetically.
ns.STAT_ORDER = {
    "ITEM_MOD_DAMAGE_PER_SECOND_SHORT",
    "RESISTANCE0_NAME", -- armor
    "ITEM_MOD_STRENGTH_SHORT",
    "ITEM_MOD_AGILITY_SHORT",
    "ITEM_MOD_STAMINA_SHORT",
    "ITEM_MOD_INTELLECT_SHORT",
    "ITEM_MOD_SPIRIT_SHORT",
    "ITEM_MOD_HEALTH_SHORT",
    "ITEM_MOD_MANA_SHORT",
    "ITEM_MOD_ATTACK_POWER_SHORT",
    "ITEM_MOD_RANGED_ATTACK_POWER_SHORT",
    "ITEM_MOD_FERAL_ATTACK_POWER_SHORT",
    "ITEM_MOD_SPELL_DAMAGE_DONE_SHORT",
    "ITEM_MOD_SPELL_HEALING_DONE_SHORT",
    "ITEM_MOD_MANA_REGENERATION_SHORT",
    -- Forever reports these with _SHORT, and one hit and one crit stat
    -- (checked in inspect logs). Enchants use the same keys (Systems/Gear.lua).
    "ITEM_MOD_HIT_RATING_SHORT",
    "ITEM_MOD_HIT_RANGED_RATING_SHORT",
    "ITEM_MOD_CRIT_RATING_SHORT",
    "ITEM_MOD_HASTE_RATING_SHORT",
    "ITEM_MOD_EXPERTISE_RATING_SHORT",
    "ITEM_MOD_DEFENSE_SKILL_RATING_SHORT",
    "ITEM_MOD_DODGE_RATING_SHORT",
    "ITEM_MOD_PARRY_RATING_SHORT",
    "ITEM_MOD_BLOCK_RATING_SHORT",
    "ITEM_MOD_BLOCK_VALUE_SHORT",
    "RESISTANCE1_NAME",
    "RESISTANCE2_NAME",
    "RESISTANCE3_NAME",
    "RESISTANCE4_NAME",
    "RESISTANCE5_NAME",
    "RESISTANCE6_NAME",
}

local ORDER_INDEX = {}
for i, key in ipairs(ns.STAT_ORDER) do ORDER_INDEX[key] = i end

-- Readable, localized label for a stat key. Prefers the game's own *_SHORT
-- string; skips format strings like "Improves hit rating by %s.".
function ns.StatLabel(key)
    for _, name in ipairs({ key .. "_SHORT", key }) do
        local text = rawget(_G, name)
        if type(text) == "string" and not ns.IsSecret(text) and text ~= "" and not text:find("%%") then
            return (text:gsub("^%l", string.upper)) -- e.g. "damage per second" -> "Damage per second"
        end
    end
    return key
end

-- Stat keys of a { [key] = value } table, sorted for display.
function ns.SortedStatKeys(stats)
    local keys = {}
    for key in pairs(stats) do keys[#keys + 1] = key end
    table.sort(keys, function(a, b)
        local ia, ib = ORDER_INDEX[a], ORDER_INDEX[b]
        if ia and ib then return ia < ib end
        if ia or ib then return ia ~= nil end
        return a < b
    end)
    return keys
end

-- ------------------------------------------------------------
-- RealScore stat names
-- Items report stats under the game's keys (above); weights in
-- Data/Weights.lua use these shorter RealScore names instead.
-- ------------------------------------------------------------

local STAT_NAMES = {
    ITEM_MOD_STRENGTH_SHORT = "STR",
    ITEM_MOD_AGILITY_SHORT = "AGI",
    ITEM_MOD_STAMINA_SHORT = "STA",
    ITEM_MOD_INTELLECT_SHORT = "INT",
    ITEM_MOD_SPIRIT_SHORT = "SPI",
    RESISTANCE0_NAME = "ARMOR",
    ITEM_MOD_ARMOR_SHORT = "ARMOR",
    ITEM_MOD_ATTACK_POWER_SHORT = "AP",
    ITEM_MOD_RANGED_ATTACK_POWER_SHORT = "RAP",
    ITEM_MOD_FERAL_ATTACK_POWER_SHORT = "FERAL_AP",
    ITEM_MOD_SPELL_DAMAGE_DONE_SHORT = "SP",
    ITEM_MOD_SPELL_POWER_SHORT = "SP",
    ITEM_MOD_SPELL_HEALING_DONE_SHORT = "HEAL",
    ITEM_MOD_ARCANE_DAMAGE_DONE_SHORT = "SP_ARCANE",
    ITEM_MOD_FIRE_DAMAGE_DONE_SHORT = "SP_FIRE",
    ITEM_MOD_FROST_DAMAGE_DONE_SHORT = "SP_FROST",
    ITEM_MOD_HOLY_DAMAGE_DONE_SHORT = "SP_HOLY",
    ITEM_MOD_NATURE_DAMAGE_DONE_SHORT = "SP_NATURE",
    ITEM_MOD_SHADOW_DAMAGE_DONE_SHORT = "SP_SHADOW",
    ITEM_MOD_MANA_REGENERATION_SHORT = "MP5",
    ITEM_MOD_POWER_REGEN0_SHORT = "MP5",
    -- "Improves your chance to hit with ranged attacks": counts for Hunters only.
    ITEM_MOD_HIT_RANGED_RATING = "RANGED_HIT",
    ITEM_MOD_HIT_RANGED_RATING_SHORT = "RANGED_HIT",
    ITEM_MOD_DEFENSE_SKILL_RATING = "DEF",
    ITEM_MOD_DEFENSE_SKILL_RATING_SHORT = "DEF",
    ITEM_MOD_DODGE_RATING = "DODGE",
    ITEM_MOD_DODGE_RATING_SHORT = "DODGE",
    ITEM_MOD_PARRY_RATING = "PARRY",
    ITEM_MOD_PARRY_RATING_SHORT = "PARRY",
    ITEM_MOD_BLOCK_RATING = "BLOCK",
    ITEM_MOD_BLOCK_RATING_SHORT = "BLOCK",
    ITEM_MOD_BLOCK_VALUE = "BLOCK_VALUE",
    ITEM_MOD_BLOCK_VALUE_SHORT = "BLOCK_VALUE",
    ITEM_MOD_EXPERTISE_RATING = "EXPERTISE",
    ITEM_MOD_EXPERTISE_RATING_SHORT = "EXPERTISE",
    ITEM_MOD_HEALTH_SHORT = "HEALTH",
    ITEM_MOD_MANA_SHORT = "MANA",
    ITEM_MOD_DAMAGE_PER_SECOND_SHORT = "DPS", -- becomes MH_DPS / OH_DPS / RANGED_DPS by slot
    RESISTANCE1_NAME = "RESIST",
    RESISTANCE2_NAME = "RESIST",
    RESISTANCE3_NAME = "RESIST",
    RESISTANCE4_NAME = "RESIST",
    RESISTANCE5_NAME = "RESIST",
    RESISTANCE6_NAME = "RESIST",
}

-- WoW Forever merged melee, ranged and spell hit (and crit) into one stat, and
-- the exact key the client reports is not certain, so match these by pattern.
-- The exception is hit for ranged attacks only (above, matched first).
local STAT_PATTERNS = {
    { "_HIT_", "HIT" },
    { "_CRIT_", "CRIT" },
    { "_HASTE_", "HASTE" },
}

-- RealScore stat name for a game stat key, or nil if not recognized.
function ns.StatName(key)
    local name = STAT_NAMES[key]
    if name then return name end
    for _, pattern in ipairs(STAT_PATTERNS) do
        if key:find(pattern[1], 1, true) then return pattern[2] end
    end
    return nil
end

-- Item budget: what one point of a stat is worth on an item, in points of a
-- primary stat (Strength = 1). A spec's scores are multiplied by its main
-- stat's budget (ns.SpecScale in Systems/Score.lua), so that equally good gear
-- scores about the same whatever the spec. Only main stats (ns.ROLE_MAIN_STATS)
-- are used.
--
-- These are fitted from inspect logs, not taken from Classic's item costs
-- (spell damage 0.86, healing 0.45), which miss what drives the scores: weapon
-- DPS (weighted 3+ per point) for physical specs, free plate armor for tanks,
-- secondary stats weighted below their cost. The fit: at level 60, each
-- role's median RealScore / GearScore (GearScore being item-level based, a
-- spec-neutral measure of how good the gear is) matches melee's, which stays
-- at 1. December 2026 export, 351 players at level 60:
--   melee 0.715 (1), ranged 0.677 (left at 1: AGI is also melee's main stat),
--   caster 0.604 -> SP 1.18, healer 0.859 -> HEAL 0.83, tank 1.032 -> STA 0.69.
-- Refit with tools/inspect_log_to_sqlite.py when more data comes in.
ns.STAT_BUDGET = {
    STR = 1, AGI = 1, INT = 1, SPI = 1,
    STA = 0.69,  -- tanks: plate armor and Stamina come with every tank item
    SP = 1.18,   -- casters: spell damage, all schools
    HEAL = 0.83, -- healers
}

-- English labels for RealScore stats (translated through ns.L, see ns.ScoreStatLabel).
ns.SCORE_STAT_LABELS = {
    STR = "Strength", AGI = "Agility", STA = "Stamina", INT = "Intellect", SPI = "Spirit",
    ARMOR = "Armor", AP = "Attack power", RAP = "Ranged attack power", FERAL_AP = "Feral attack power",
    SP = "Spell damage", HEAL = "Healing",
    SP_ARCANE = "Arcane damage", SP_FIRE = "Fire damage", SP_FROST = "Frost damage",
    SP_HOLY = "Holy damage", SP_NATURE = "Nature damage", SP_SHADOW = "Shadow damage",
    MP5 = "Mana per 5 sec", HIT = "Hit", RANGED_HIT = "Ranged hit", CRIT = "Crit", HASTE = "Haste",
    EXPERTISE = "Expertise", DEF = "Defense", DODGE = "Dodge", PARRY = "Parry",
    BLOCK = "Block", BLOCK_VALUE = "Block value", HEALTH = "Health", MANA = "Mana",
    MH_DPS = "Main-hand DPS", OH_DPS = "Off-hand DPS", RANGED_DPS = "Ranged DPS", RESIST = "Resistances",
}

-- The game's own (already translated) label for a RealScore stat, if it has one.
local GAME_LABEL_KEYS = {
    STR = "ITEM_MOD_STRENGTH_SHORT", AGI = "ITEM_MOD_AGILITY_SHORT", STA = "ITEM_MOD_STAMINA_SHORT",
    INT = "ITEM_MOD_INTELLECT_SHORT", SPI = "ITEM_MOD_SPIRIT_SHORT", ARMOR = "RESISTANCE0_NAME",
    AP = "ITEM_MOD_ATTACK_POWER_SHORT", RAP = "ITEM_MOD_RANGED_ATTACK_POWER_SHORT",
    FERAL_AP = "ITEM_MOD_FERAL_ATTACK_POWER_SHORT", SP = "ITEM_MOD_SPELL_DAMAGE_DONE_SHORT",
    HEAL = "ITEM_MOD_SPELL_HEALING_DONE_SHORT", MP5 = "ITEM_MOD_MANA_REGENERATION_SHORT",
    EXPERTISE = "ITEM_MOD_EXPERTISE_RATING_SHORT", DEF = "ITEM_MOD_DEFENSE_SKILL_RATING_SHORT",
    BLOCK_VALUE = "ITEM_MOD_BLOCK_VALUE_SHORT", HEALTH = "ITEM_MOD_HEALTH_SHORT", MANA = "ITEM_MOD_MANA_SHORT",
}

-- Stats reported in tenths of a percent.
local PERCENT_STATS = { HIT = true, RANGED_HIT = true, CRIT = true, HASTE = true, DODGE = true, PARRY = true, BLOCK = true }

-- Display label for a RealScore stat name: the game's translated label where
-- it has one, else ours (English unless translated in Localization.lua).
function ns.ScoreStatLabel(name)
    local label
    local gameKey = GAME_LABEL_KEYS[name]
    if gameKey then
        label = ns.StatLabel(gameKey)
        if label == gameKey then label = nil end -- the game has no such string
    end
    label = label or ns.L[ns.SCORE_STAT_LABELS[name] or name]
    if PERCENT_STATS[name] then label = label .. " (0.1%)" end
    return label
end

function ns.FormatNumber(value)
    if value == math.floor(value) then return tostring(value) end
    return string.format("%.1f", value)
end
