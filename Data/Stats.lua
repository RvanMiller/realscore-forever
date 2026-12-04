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
    "ITEM_MOD_HIT_MELEE_RATING",
    "ITEM_MOD_HIT_RANGED_RATING",
    "ITEM_MOD_HIT_SPELL_RATING",
    "ITEM_MOD_CRIT_MELEE_RATING",
    "ITEM_MOD_CRIT_RANGED_RATING",
    "ITEM_MOD_CRIT_SPELL_RATING",
    "ITEM_MOD_HASTE_RATING",
    "ITEM_MOD_DEFENSE_SKILL_RATING",
    "ITEM_MOD_DODGE_RATING",
    "ITEM_MOD_PARRY_RATING",
    "ITEM_MOD_BLOCK_RATING",
    "ITEM_MOD_BLOCK_VALUE",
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

function ns.FormatNumber(value)
    if value == math.floor(value) then return tostring(value) end
    return string.format("%.1f", value)
end
