-- RealScore: the traditional Gear Score, based on item level and rarity only
-- (no stats). Uses the GearScoreLite formula that Classic Gear Score addons use:
--   itemScore = floor((itemLevel - A) / B * slotModifier * 1.8618 * qualityScale)
-- A and B depend on rarity (and whether item level is above 120). Shown next
-- to RealScore unless turned off with /realscore gs.
local _, ns = ...

local SCALE = 1.8618

-- How much each equipment slot counts.
local SLOT_MODIFIER = {
    INVTYPE_HEAD = 1.0, INVTYPE_CHEST = 1.0, INVTYPE_ROBE = 1.0, INVTYPE_LEGS = 1.0,
    INVTYPE_SHOULDER = 0.75, INVTYPE_WAIST = 0.75, INVTYPE_FEET = 0.75, INVTYPE_HAND = 0.75,
    INVTYPE_NECK = 0.5625, INVTYPE_WRIST = 0.5625, INVTYPE_FINGER = 0.5625,
    INVTYPE_CLOAK = 0.5625, INVTYPE_TRINKET = 0.5625,
    INVTYPE_2HWEAPON = 2.0,
    INVTYPE_WEAPON = 1.0, INVTYPE_WEAPONMAINHAND = 1.0, INVTYPE_WEAPONOFFHAND = 1.0,
    INVTYPE_SHIELD = 1.0, INVTYPE_HOLDABLE = 1.0,
    INVTYPE_RANGED = 0.3164, INVTYPE_RANGEDRIGHT = 0.3164, INVTYPE_THROWN = 0.3164, INVTYPE_RELIC = 0.3164,
}

-- { A, B } per rarity (2 uncommon, 3 rare, 4 epic), for item level > 120 and <= 120.
local FORMULA_HIGH = { [2] = { 73.0, 1.0 }, [3] = { 81.375, 0.8125 }, [4] = { 91.45, 0.65 } }
local FORMULA_LOW = { [1] = { 0.0, 2.25 }, [2] = { 8.0, 2.0 }, [3] = { 0.75, 1.8 }, [4] = { 26.0, 1.2 } }

-- Hunters: the ranged weapon is their main weapon.
local HUNTER_SLOT_FACTOR = { [16] = 0.3164, [17] = 0.3164, [18] = 5.3224 }

local GetItemInfoFn = (C_Item and C_Item.GetItemInfo) or GetItemInfo
local GetItemInfoInstantFn = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
local GetDetailedItemLevelFn = (C_Item and C_Item.GetDetailedItemLevelInfo) or GetDetailedItemLevelInfo

-- Gear Score of one item (the item's data must be loaded), or 0.
function ns.ItemGearScore(link, slotID, classToken)
    local _, _, rarity, itemLevel = ns.Call(GetItemInfoFn, link)
    local _, _, _, equipLoc = ns.Call(GetItemInfoInstantFn, link)
    rarity = ns.Num(rarity)
    itemLevel = ns.Num(ns.Call(GetDetailedItemLevelFn, link)) or ns.Num(itemLevel)
    local slotModifier = type(equipLoc) == "string" and not ns.IsSecret(equipLoc) and SLOT_MODIFIER[equipLoc]
    if not (rarity and itemLevel and slotModifier) then return 0 end

    local qualityScale = 1
    if rarity == 5 then                 -- legendary: scored as epic, x1.3
        qualityScale, rarity = 1.3, 4
    elseif rarity <= 1 then             -- poor/common: almost nothing
        qualityScale, rarity = 0.005, 2
    elseif rarity > 5 then              -- artifact/heirloom: scored as rare
        rarity = 3
    end

    local formula = (itemLevel > 120 and FORMULA_HIGH or FORMULA_LOW)[rarity]
    if not formula then return 0 end

    local factor = classToken == "HUNTER" and HUNTER_SLOT_FACTOR[slotID] or 1
    local score = math.floor((itemLevel - formula[1]) / formula[2] * slotModifier * SCALE * qualityScale * factor)
    return math.max(score, 0)
end

-- Gear Score of a gear scan (from ns:ScanGear). Also stores each item's score
-- as item.gearScore. Returns the total.
function ns.ScanGearScore(scan, classToken)
    local total = 0
    for _, item in ipairs(scan.items) do
        item.gearScore = ns.ItemGearScore(item.link, item.slot, classToken)
        total = total + item.gearScore
    end
    return total
end
