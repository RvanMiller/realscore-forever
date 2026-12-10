-- RealScore: equipment scanning. Reads each equipped item's stats with
-- C_Item.GetItemStats, adds its enchant's (read from the item's tooltip
-- data), and sums them. Item data may not be cached yet (e.g.
-- right after login); such items are requested from the server and reported
-- as pending, and ns:ScanGearWhenReady waits for them.
local _, ns = ...

-- Equipment slots that count toward the score (shirt 4 and tabard 19 excluded).
-- Labels are English.
ns.GEAR_SLOTS = {
    { id = 1,  label = "Head" },
    { id = 2,  label = "Neck" },
    { id = 3,  label = "Shoulder" },
    { id = 15, label = "Back" },
    { id = 5,  label = "Chest" },
    { id = 9,  label = "Wrist" },
    { id = 10, label = "Hands" },
    { id = 6,  label = "Waist" },
    { id = 7,  label = "Legs" },
    { id = 8,  label = "Feet" },
    { id = 11, label = "Finger 1" },
    { id = 12, label = "Finger 2" },
    { id = 13, label = "Trinket 1" },
    { id = 14, label = "Trinket 2" },
    { id = 16, label = "Main Hand" },
    { id = 17, label = "Off Hand" },
    { id = 18, label = "Ranged" },
}

local GetItemInfoFn = (C_Item and C_Item.GetItemInfo) or GetItemInfo
local GetItemStatsFn = (C_Item and C_Item.GetItemStats) or GetItemStats
local GetItemInfoInstantFn = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
local RequestLoadFn = C_Item and C_Item.RequestLoadItemDataByID

-- True if the client has this item's data; otherwise asks the server for it.
function ns.EnsureItemLoaded(link)
    if ns.Call(GetItemInfoFn, link) ~= nil then return true end
    local itemID = ns.Call(GetItemInfoInstantFn, link)
    if type(itemID) == "number" and not ns.IsSecret(itemID) then
        ns.Call(RequestLoadFn, itemID)
    end
    return false
end

-- Returns { [statKey] = value } for an item link (empty if it has no stats).
function ns.GetItemStats(link)
    local stats = {}
    local raw = ns.Call(GetItemStatsFn, link)
    if type(raw) ~= "table" or ns.IsSecret(raw) then return stats end
    for key, value in pairs(raw) do
        if type(key) == "string" and type(value) == "number" and not ns.IsSecret(value) then
            stats[key] = value
        end
    end
    return stats
end

-- ------------------------------------------------------------
-- Enchants. C_Item.GetItemStats leaves them out, so they are read from the
-- item's tooltip data: the line of type ItemEnchantmentPermanent, e.g.
-- "Enchanted: Strength +5" (WoW Forever puts the stat first). The tooltip is
-- built from the item link, which carries the enchant, so this also works for
-- other players' items after the inspect data is gone.
-- ------------------------------------------------------------

local GetTooltipHyperlinkFn = C_TooltipInfo and C_TooltipInfo.GetHyperlink
local ENCHANT_LINE_TYPE = Enum and Enum.TooltipDataLineType
    and Enum.TooltipDataLineType.ItemEnchantmentPermanent or 15

-- "Enchanted: %s" -> a pattern taking the "%s" part.
local ENCHANTED_PATTERN = type(ENCHANTED_TOOLTIP_LINE) == "string"
    and "^" .. ENCHANTED_TOOLTIP_LINE:gsub("[%^%$%(%)%.%[%]%*%+%-%?]", "%%%0"):gsub("%%s", "(.+)") .. "$"
    or nil

local ALL_STATS = {
    "ITEM_MOD_STRENGTH_SHORT", "ITEM_MOD_AGILITY_SHORT", "ITEM_MOD_STAMINA_SHORT",
    "ITEM_MOD_INTELLECT_SHORT", "ITEM_MOD_SPIRIT_SHORT",
}
local ALL_RESISTANCES = {
    "RESISTANCE1_NAME", "RESISTANCE2_NAME", "RESISTANCE3_NAME",
    "RESISTANCE4_NAME", "RESISTANCE5_NAME", "RESISTANCE6_NAME",
}

-- Enchant wording that isn't one of the game's stat labels (English). The
-- keys are the ones items report (C_Item.GetItemStats), so an enchant's stats
-- add up with the gear's under the same key.
local SPELL_DAMAGE = "ITEM_MOD_SPELL_DAMAGE_DONE_SHORT"
local HEALING = "ITEM_MOD_SPELL_HEALING_DONE_SHORT"
local HIT = "ITEM_MOD_HIT_RATING_SHORT"
local CRIT = "ITEM_MOD_CRIT_RATING_SHORT"
local HASTE = "ITEM_MOD_HASTE_RATING_SHORT"
local DEFENSE = "ITEM_MOD_DEFENSE_SKILL_RATING_SHORT"
local DODGE = "ITEM_MOD_DODGE_RATING_SHORT"
local PARRY = "ITEM_MOD_PARRY_RATING_SHORT"
local BLOCK = "ITEM_MOD_BLOCK_RATING_SHORT"
local ENCHANT_ALIASES = {
    ["stats"] = ALL_STATS,
    ["all stats"] = ALL_STATS,
    ["all resistances"] = ALL_RESISTANCES,
    ["spell damage and healing"] = { SPELL_DAMAGE, HEALING },
    ["healing and spell damage"] = { SPELL_DAMAGE, HEALING },
    ["spell power"] = { SPELL_DAMAGE, HEALING },
    ["spell damage"] = { SPELL_DAMAGE },
    ["damage spells"] = { SPELL_DAMAGE }, -- "Healing Spells +16, Damage Spells +6"
    ["healing"] = { HEALING },
    ["healing spells"] = { HEALING },
    ["arcane damage"] = { "ITEM_MOD_ARCANE_DAMAGE_DONE_SHORT" },
    ["fire damage"] = { "ITEM_MOD_FIRE_DAMAGE_DONE_SHORT" },
    ["frost damage"] = { "ITEM_MOD_FROST_DAMAGE_DONE_SHORT" },
    ["holy damage"] = { "ITEM_MOD_HOLY_DAMAGE_DONE_SHORT" },
    ["nature damage"] = { "ITEM_MOD_NATURE_DAMAGE_DONE_SHORT" },
    ["shadow damage"] = { "ITEM_MOD_SHADOW_DAMAGE_DONE_SHORT" },
    ["attack power"] = { "ITEM_MOD_ATTACK_POWER_SHORT" },
    ["ranged attack power"] = { "ITEM_MOD_RANGED_ATTACK_POWER_SHORT" },
    ["hit"] = { HIT },
    ["hit rating"] = { HIT },
    ["crit"] = { CRIT },
    ["critical strike"] = { CRIT },
    ["crit rating"] = { CRIT },
    ["critical strike rating"] = { CRIT },
    ["haste"] = { HASTE },
    ["defense"] = { DEFENSE },
    ["defense rating"] = { DEFENSE },
    ["defense skill"] = { DEFENSE },
    ["dodge"] = { DODGE },
    ["dodge rating"] = { DODGE },
    ["parry"] = { PARRY },
    ["parry rating"] = { PARRY },
    ["block"] = { BLOCK },
    ["block rating"] = { BLOCK },
    ["block value"] = { "ITEM_MOD_BLOCK_VALUE_SHORT" },
    ["armor"] = { "RESISTANCE0_NAME" },
    ["health"] = { "ITEM_MOD_HEALTH_SHORT" },
    ["hp"] = { "ITEM_MOD_HEALTH_SHORT" },
    ["mana"] = { "ITEM_MOD_MANA_SHORT" },
    ["mana regen"] = { "ITEM_MOD_MANA_REGENERATION_SHORT" },
    ["mana every 5 sec"] = { "ITEM_MOD_MANA_REGENERATION_SHORT" },
    ["mana per 5 sec"] = { "ITEM_MOD_MANA_REGENERATION_SHORT" },
    ["mp5"] = { "ITEM_MOD_MANA_REGENERATION_SHORT" },
}

-- Stats in percent: items report them in tenths of a percent.
local PERCENT_KEYS = {
    [HIT] = true, [CRIT] = true, [HASTE] = true, [DODGE] = true, [PARRY] = true, [BLOCK] = true,
}

-- Lowercased stat name -> game stat keys: the game's own (translated) labels
-- first, the English aliases for whatever they don't cover. Built on first use.
local statNames
local function StatNames()
    if statNames then return statNames end
    statNames = {}
    for name, keys in pairs(ENCHANT_ALIASES) do statNames[name] = keys end
    for _, key in ipairs(ns.STAT_ORDER) do
        local label = ns.StatLabel(key)
        if label ~= key then statNames[label:lower()] = { key } end
    end
    return statNames
end

local function Trim(text)
    return (text:gsub("^%s+", ""):gsub("[%s%.]+$", ""))
end

-- One "Strength +5" / "+5 Strength" / "+1% Hit" piece: adds its stats to
-- `stats` and returns true, or returns false if it isn't understood.
local function ParseEnchantPiece(piece, stats)
    piece = Trim(piece)
    local name, number = piece:match("^(.-)%s*%+(%d+%.?%d*)%%?$")
    if not name then
        number, name = piece:match("^%+?(%d+%.?%d*)%%?%s+(.+)$")
    end
    local value = tonumber(number)
    local keys = name and StatNames()[Trim(name):lower()]
    if not (value and keys) then return false end
    for _, key in ipairs(keys) do
        stats[key] = (stats[key] or 0) + (PERCENT_KEYS[key] and value * 10 or value)
    end
    return true
end

-- Raw stats of an enchant's text ("Strength +5", "+30 Spell Damage and
-- Healing", "+5 Stamina, +5 Spirit"), or nil if any part isn't understood
-- (named enchants such as "Crusader" have no stats to read).
function ns.ParseEnchantText(text)
    local stats = {}
    if ParseEnchantPiece(text, stats) then return stats end
    stats = {}
    for piece in (text:gsub(" and ", ",") .. ","):gmatch("([^,]+),") do
        if not ParseEnchantPiece(piece, stats) then return nil end
    end
    return next(stats) and stats or nil
end

-- The enchant ID in an item link, or nil if it has none.
function ns.ItemEnchantID(link)
    local id = tonumber(link:match("item:%-?%d+:(%d+)"))
    return id and id > 0 and id or nil
end

-- [item string] = { text, stats } or false (no enchant), for this session.
local enchantCache = {}

-- An item's enchant: { text = "Strength +5", stats = { [gameKey] = value } or nil },
-- or nil if the item has none (or its tooltip couldn't be read). stats is nil
-- when the text isn't understood. The item must be loaded.
function ns.GetItemEnchant(link)
    local itemString = link:match("|H(item:[^|]+)|h") or link
    local cached = enchantCache[itemString]
    if cached ~= nil then return cached or nil end

    local data = ns.Call(GetTooltipHyperlinkFn, link)
    if type(data) ~= "table" or ns.IsSecret(data) or type(data.lines) ~= "table" then
        return nil -- not readable now; don't remember that
    end
    local enchant = false
    for _, line in ipairs(data.lines) do
        local text = line.leftText
        if ns.Num(line.type) == ENCHANT_LINE_TYPE and type(text) == "string" and not ns.IsSecret(text) then
            text = text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
            text = ENCHANTED_PATTERN and text:match(ENCHANTED_PATTERN) or text
            enchant = { text = text, stats = ns.ParseEnchantText(text) }
            if not enchant.stats then
                ns:Debug("Enchant not understood: \"" .. text .. "\" (enchant "
                    .. tostring(ns.ItemEnchantID(link)) .. ")")
            end
            break
        end
    end
    -- An enchant ID but no enchant line: the tooltip may be incomplete; try again later.
    if not enchant and ns.ItemEnchantID(link) then return nil end
    enchantCache[itemString] = enchant
    return enchant or nil
end

local GetDetailedItemLevelFn = (C_Item and C_Item.GetDetailedItemLevelInfo) or GetDetailedItemLevelInfo

-- An item's quality (4 = epic), item level and equip location
-- ("INVTYPE_2HWEAPON", ...); each nil if unreadable. The item must be loaded.
function ns.ItemQualityLevel(link)
    local _, _, quality, itemLevel, _, _, _, _, equipLoc = ns.Call(GetItemInfoFn, link)
    itemLevel = ns.Num(ns.Call(GetDetailedItemLevelFn, link)) or ns.Num(itemLevel)
    if type(equipLoc) ~= "string" or ns.IsSecret(equipLoc) then equipLoc = nil end
    return ns.Num(quality), itemLevel, equipLoc
end

-- Scans a unit's equipment once. Returns:
--   { totals = { [statKey] = sum }, pending = n, enchantsPending = n,
--     items = { {slot, label, link, stats, baseStats, enchant, enchantUnread,
--                quality, itemLevel, equipLoc}, ... } }
-- stats: the item's stats with its enchant's; baseStats: without (what
-- GetItemStats reports); enchant: ns.GetItemEnchant, or nil.
-- An equipped item counts as pending until both its link and its data are
-- available. Right after an inspect, GetInventoryItemID already knows what is
-- worn, but GetInventoryItemLink can still return nil for some slots.
-- enchantsPending: items whose link has an enchant but whose tooltip data
-- doesn't show it yet (enchantUnread). The enchant line often arrives a moment
-- after the item: an inspect log had two in three enchants missing before
-- ns:ScanGearWhenReady waited for them. Those items are scored without it.
function ns:ScanGear(unit)
    unit = unit or "player"
    local result = { totals = {}, items = {}, pending = 0, enchantsPending = 0 }
    for _, slot in ipairs(ns.GEAR_SLOTS) do
        local link = ns.Call(GetInventoryItemLink, unit, slot.id)
        if type(link) ~= "string" or ns.IsSecret(link) then link = nil end
        local itemID = ns.Num(ns.Call(GetInventoryItemID, unit, slot.id))

        if link and ns.EnsureItemLoaded(link) then
            local baseStats = ns.GetItemStats(link)
            local enchant = ns.GetItemEnchant(link)
            local enchantUnread = not enchant and ns.ItemEnchantID(link) ~= nil
            if enchantUnread then result.enchantsPending = result.enchantsPending + 1 end
            ns.CheckItemForUnknowns(link) -- Systems/Unknowns.lua
            local stats = {}
            for key, value in pairs(baseStats) do stats[key] = value end
            for key, value in pairs(enchant and enchant.stats or {}) do
                stats[key] = (stats[key] or 0) + value
            end
            for key, value in pairs(stats) do
                result.totals[key] = (result.totals[key] or 0) + value
            end
            local quality, itemLevel, equipLoc = ns.ItemQualityLevel(link)
            result.items[#result.items + 1] = {
                slot = slot.id, label = slot.label, link = link,
                stats = stats, baseStats = baseStats, enchant = enchant, enchantUnread = enchantUnread or nil,
                quality = quality, itemLevel = itemLevel, equipLoc = equipLoc,
            }
        elseif link or itemID then
            -- Something is worn here, but its link or data hasn't arrived yet.
            result.pending = result.pending + 1
            if itemID then ns.Call(RequestLoadFn, itemID) end
        end
    end
    return result
end

-- Scans, waiting up to ~5 seconds for uncached items and enchants, then calls
-- callback(result). If some items never load, result.pending is still > 0;
-- enchants, result.enchantsPending. Checks often: after an inspect, links and
-- item data usually arrive within a fraction of a second.
local SCAN_INTERVAL = 0.1
local SCAN_TRIES = 50

function ns:ScanGearWhenReady(unit, callback)
    ns.Retry(function(isLastTry)
        local result = ns:ScanGear(unit)
        if (result.pending == 0 and result.enchantsPending == 0) or isLastTry then
            callback(result)
            return true
        end
    end, SCAN_TRIES, SCAN_INTERVAL)
end

function ns:PLAYER_EQUIPMENT_CHANGED(slot)
    self:Debug("Equipment changed in slot " .. tostring(slot))
    self:Fire("PLAYER_CHANGED", "gear")
end
ns:RegisterEventIfValid("PLAYER_EQUIPMENT_CHANGED")
