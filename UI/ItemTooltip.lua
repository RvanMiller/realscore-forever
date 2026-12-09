-- RealScore: adds to item tooltips what the item is worth for your current
-- spec, and the difference from what you have equipped in that slot.
--   Rings and trinkets: compared with the weaker of your two.
--   Two-handers: compared with main hand + off hand together.
--   One-handers: compared with your main hand.
--   Hit is worth what it adds to the rest of your gear: past your hit cap it
--   counts less, so the difference is how much your RealScore would change.
--   Enchants are left out on both sides: the items themselves are compared.
--   Items your class can never equip (wrong armor or weapon type, or another
--   class's "Classes:" item) get no lines. Items you are too low level for
--   are still scored.
-- Not handled yet: an off-hand item while wearing a two-hander.
local _, ns = ...
local L = ns.L

-- Equipment slots an item type goes in.
local SLOTS_BY_EQUIP_LOC = {
    INVTYPE_HEAD = { 1 }, INVTYPE_NECK = { 2 }, INVTYPE_SHOULDER = { 3 }, INVTYPE_CLOAK = { 15 },
    INVTYPE_CHEST = { 5 }, INVTYPE_ROBE = { 5 }, INVTYPE_WRIST = { 9 }, INVTYPE_HAND = { 10 },
    INVTYPE_WAIST = { 6 }, INVTYPE_LEGS = { 7 }, INVTYPE_FEET = { 8 },
    INVTYPE_FINGER = { 11, 12 }, INVTYPE_TRINKET = { 13, 14 },
    INVTYPE_WEAPON = { 16 }, INVTYPE_WEAPONMAINHAND = { 16 }, INVTYPE_2HWEAPON = { 16 },
    INVTYPE_WEAPONOFFHAND = { 17 }, INVTYPE_SHIELD = { 17 }, INVTYPE_HOLDABLE = { 17 },
    INVTYPE_RANGED = { 18 }, INVTYPE_RANGEDRIGHT = { 18 }, INVTYPE_THROWN = { 18 }, INVTYPE_RELIC = { 18 },
}

local GetItemInfoInstantFn = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant

-- The start of the tooltip's "Classes: Paladin" line, e.g. "Classes: ".
local CLASSES_PREFIX = type(ITEM_CLASSES_ALLOWED) == "string" and ITEM_CLASSES_ALLOWED:match("^(.-)%%s")

-- True if the tooltip has a "Classes:" line in red: the item is for other classes.
local function IsForOtherClasses(tooltip)
    local name = CLASSES_PREFIX and CLASSES_PREFIX ~= "" and tooltip.GetName and tooltip:GetName()
    if type(name) ~= "string" or ns.IsSecret(name) then return false end
    for i = 2, tooltip:NumLines() do
        local line = _G[name .. "TextLeft" .. i]
        local text = line and line:GetText()
        if type(text) == "string" and not ns.IsSecret(text) and text:sub(1, #CLASSES_PREFIX) == CLASSES_PREFIX then
            local r, g, b = line:GetTextColor()
            r, g, b = ns.Num(r), ns.Num(g), ns.Num(b)
            return r ~= nil and g ~= nil and b ~= nil and r > 0.9 and g < 0.3 and b < 0.3
        end
    end
    return false
end

-- The player's equipped item in a slot (from the cached scan), or nil.
local function EquippedItem(slotID)
    for _, item in ipairs(ns.playerResult.scan.items) do
        if item.slot == slotID then return item end
    end
    return nil
end

-- What equipping this item would replace: the replaced items (none for an
-- empty slot), and the equipped item if this exact item is already worn there.
local function ReplacedItems(equipLoc, slots, link)
    if equipLoc == "INVTYPE_2HWEAPON" then
        local mainHand, offHand = EquippedItem(16), EquippedItem(17)
        local equipped = mainHand and mainHand.link == link and mainHand or nil
        local items = {}
        if mainHand then items[#items + 1] = mainHand end
        if offHand then items[#items + 1] = offHand end
        return items, equipped
    end
    local weakest, lowest, equipped
    for _, slotID in ipairs(slots) do
        local item = EquippedItem(slotID)
        if item and item.link == link then equipped = item end
        local value = item and item.realScore or 0
        if not lowest or value < lowest then weakest, lowest = item, value end
    end
    return { weakest }, equipped
end

local function OnItemTooltip(tooltip)
    if not ns.db then return end
    local ok, _, link = pcall(tooltip.GetItem, tooltip)
    if not ok or type(link) ~= "string" or ns.IsSecret(link) then return end
    local _, _, _, equipLoc, _, itemClassID, itemSubclassID = ns.Call(GetItemInfoInstantFn, link)
    local slots = type(equipLoc) == "string" and not ns.IsSecret(equipLoc) and SLOTS_BY_EQUIP_LOC[equipLoc]
    if not slots then return end
    -- Any gear, also other classes' and with item scores hidden (Systems/Unknowns.lua).
    ns.CheckItemForUnknowns(link)

    if not ns.db.showItemTooltip then return end
    local result = ns.playerResult
    if not (result and result.weights) then return end
    -- Nothing for items the class can never equip (Data/Proficiency.lua).
    local classToken = result.spec and result.spec.class
    if not ns.ClassCanEquip(classToken, ns.Num(itemClassID), ns.Num(itemSubclassID), equipLoc) then return end
    local okLines, otherClasses = pcall(IsForOtherClasses, tooltip)
    if okLines and otherClasses then return end

    local rawStats = ns.GetItemStats(link)
    if not next(rawStats) then return end
    local replacedItems, equipped = ReplacedItems(equipLoc, slots, link)
    -- Worth in your gear: hit past your hit cap counts less (Systems/Score.lua).
    local value, replaced = ns.ScoreItemSwap(result, rawStats, slots[1], replacedItems)
    -- Worn: its own worth in your gear, without its enchant like any other item.
    if equipped then value = ns.ScoreItemSwap(result, rawStats, equipped.slot, { equipped }) end

    local valueText = tostring(math.floor(value + 0.5))
    if equipped then
        valueText = valueText .. " |cff999999(" .. L["equipped"] .. ")|r"
    else
        local diff = math.floor(value - replaced + 0.5)
        if diff > 0 then
            valueText = valueText .. " |cff00ff00(+" .. diff .. ")|r"
        elseif diff < 0 then
            valueText = valueText .. " |cffff4040(" .. diff .. ")|r"
        else
            valueText = valueText .. " |cff999999(+0)|r"
        end
    end

    local specName = result.spec and result.spec.name
    tooltip:AddDoubleLine("RealScore" .. (specName and (" (" .. specName .. ")") or ""), valueText, 1, 0.82, 0, 1, 1, 1)
    if ns.db.showGearScore then
        tooltip:AddDoubleLine("GearScore", ns.ItemGearScore(link, slots[1], result.spec.class), 1, 0.82, 0, 1, 1, 1)
    end
    tooltip:Show()
end

ns.AddTooltipPostCall("Item", "OnTooltipSetItem", OnItemTooltip)
