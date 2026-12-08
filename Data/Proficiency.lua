-- RealScore: the armor and weapon types each class can equip.
--
-- What a class can learn at any level, not what the character knows now:
-- mail (Hunter, Shaman) and plate (Warrior, Paladin) count before level 40,
-- and weapon skills and dual wield count before they are trained. Item tooltips use it to
-- leave out items the class can never wear (UI/ItemTooltip.lua).
--
-- Keyed by the item's class and subclass IDs (C_Item.GetItemInfoInstant).
-- A type not listed here (cosmetic armor, miscellaneous weapons, fishing
-- poles, ...) counts as usable by every class.
local _, ns = ...

ns.ITEM_CLASS_WEAPON = 2
ns.ITEM_CLASS_ARMOR = 4

-- Enum.ItemArmorSubclass
local CLOTH, LEATHER, MAIL, PLATE, SHIELD, LIBRAM, IDOL, TOTEM = 1, 2, 3, 4, 6, 7, 8, 9
-- Enum.ItemWeaponSubclass
local AXE1H, AXE2H, BOW, GUN, MACE1H, MACE2H, POLEARM, SWORD1H, SWORD2H = 0, 1, 2, 3, 4, 5, 6, 7, 8
local STAFF, FIST, DAGGER, THROWN, CROSSBOW, WAND = 10, 13, 15, 16, 18, 19

-- Subclasses that only some classes can equip, per item class.
ns.RESTRICTED_SUBCLASSES = {
    [ns.ITEM_CLASS_ARMOR] = {
        [LEATHER] = true, [MAIL] = true, [PLATE] = true, [SHIELD] = true,
        [LIBRAM] = true, [IDOL] = true, [TOTEM] = true,
    },
    [ns.ITEM_CLASS_WEAPON] = {
        [AXE1H] = true, [AXE2H] = true, [BOW] = true, [GUN] = true, [MACE1H] = true, [MACE2H] = true,
        [POLEARM] = true, [SWORD1H] = true, [SWORD2H] = true, [STAFF] = true, [FIST] = true,
        [DAGGER] = true, [THROWN] = true, [CROSSBOW] = true, [WAND] = true,
    },
}

local function Set(list)
    local set = {}
    for _, id in ipairs(list) do set[id] = true end
    return set
end

-- Of the restricted subclasses above, the ones each class can equip.
ns.CLASS_PROFICIENCIES = {
    WARRIOR = {
        [ns.ITEM_CLASS_ARMOR] = Set({ CLOTH, LEATHER, MAIL, PLATE, SHIELD }),
        [ns.ITEM_CLASS_WEAPON] = Set({ AXE1H, AXE2H, BOW, GUN, MACE1H, MACE2H, POLEARM, SWORD1H, SWORD2H,
            STAFF, FIST, DAGGER, THROWN, CROSSBOW }),
    },
    PALADIN = {
        [ns.ITEM_CLASS_ARMOR] = Set({ CLOTH, LEATHER, MAIL, PLATE, SHIELD, LIBRAM }),
        [ns.ITEM_CLASS_WEAPON] = Set({ AXE1H, AXE2H, MACE1H, MACE2H, POLEARM, SWORD1H, SWORD2H }),
    },
    HUNTER = {
        [ns.ITEM_CLASS_ARMOR] = Set({ CLOTH, LEATHER, MAIL }),
        [ns.ITEM_CLASS_WEAPON] = Set({ AXE1H, AXE2H, BOW, GUN, POLEARM, SWORD1H, SWORD2H, STAFF, FIST,
            DAGGER, THROWN, CROSSBOW }),
    },
    ROGUE = {
        [ns.ITEM_CLASS_ARMOR] = Set({ CLOTH, LEATHER }),
        [ns.ITEM_CLASS_WEAPON] = Set({ BOW, GUN, MACE1H, SWORD1H, FIST, DAGGER, THROWN, CROSSBOW }),
    },
    SHAMAN = {
        [ns.ITEM_CLASS_ARMOR] = Set({ CLOTH, LEATHER, MAIL, SHIELD, TOTEM }),
        [ns.ITEM_CLASS_WEAPON] = Set({ AXE1H, AXE2H, MACE1H, MACE2H, STAFF, FIST, DAGGER }),
    },
    DRUID = {
        [ns.ITEM_CLASS_ARMOR] = Set({ CLOTH, LEATHER, IDOL }),
        [ns.ITEM_CLASS_WEAPON] = Set({ MACE1H, MACE2H, STAFF, FIST, DAGGER }),
    },
    PRIEST = {
        [ns.ITEM_CLASS_ARMOR] = Set({ CLOTH }),
        [ns.ITEM_CLASS_WEAPON] = Set({ MACE1H, STAFF, DAGGER, WAND }),
    },
    MAGE = {
        [ns.ITEM_CLASS_ARMOR] = Set({ CLOTH }),
        [ns.ITEM_CLASS_WEAPON] = Set({ SWORD1H, STAFF, DAGGER, WAND }),
    },
    WARLOCK = {
        [ns.ITEM_CLASS_ARMOR] = Set({ CLOTH }),
        [ns.ITEM_CLASS_WEAPON] = Set({ SWORD1H, STAFF, DAGGER, WAND }),
    },
}

-- Classes that can dual-wield, so can equip off-hand-only weapons. Shamans
-- can't in WoW Forever.
ns.CLASS_DUAL_WIELD = { WARRIOR = true, ROGUE = true, HUNTER = true }

-- False if the class can never equip this item (its class, subclass and
-- equip location); true when it can or when it isn't known (an unknown
-- class or item type).
function ns.ClassCanEquip(classToken, itemClassID, itemSubclassID, equipLoc)
    if equipLoc == "INVTYPE_WEAPONOFFHAND" and ns.CLASS_PROFICIENCIES[classToken]
        and not ns.CLASS_DUAL_WIELD[classToken] then
        return false
    end
    local restricted = ns.RESTRICTED_SUBCLASSES[itemClassID]
    if not (restricted and restricted[itemSubclassID]) then return true end
    local proficiencies = classToken and ns.CLASS_PROFICIENCIES[classToken]
    if not proficiencies then return true end
    return proficiencies[itemClassID][itemSubclassID] == true
end
