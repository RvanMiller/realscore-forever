-- RealScore: stat weights per class and talent tree.
-- Shape: ns.Weights[CLASS_TOKEN][treeIndex][STAT_KEY] = weight
--   CLASS_TOKEN : English class token from UnitClass (e.g. "SHAMAN")
--   treeIndex   : 1-3, the talent tree with the most points, in the order the
--                 game's talent window shows them (see Systems/Spec.lua).
--                 Expected to be the classic order (e.g. Shaman: 1 Elemental,
--                 2 Enhancement, 3 Restoration); `/realscore stats` prints the
--                 tree names so this can be checked per class.
--   STAT_KEY    : C_Item.GetItemStats keys, e.g. "ITEM_MOD_STRENGTH_SHORT" (same in every locale)
-- Weights are empty placeholders until researched (see PLAN.md, Phase 2).
local _, ns = ...

ns.Weights = {
    DRUID   = { {}, {}, {} }, -- Balance, Feral Combat, Restoration
    HUNTER  = { {}, {}, {} }, -- Beast Mastery, Marksmanship, Survival
    MAGE    = { {}, {}, {} }, -- Arcane, Fire, Frost
    PALADIN = { {}, {}, {} }, -- Holy, Protection, Retribution
    PRIEST  = { {}, {}, {} }, -- Discipline, Holy, Shadow
    ROGUE   = { {}, {}, {} }, -- Assassination, Combat, Subtlety
    SHAMAN  = { {}, {}, {} }, -- Elemental, Enhancement, Restoration
    WARLOCK = { {}, {}, {} }, -- Affliction, Demonology, Destruction
    WARRIOR = { {}, {}, {} }, -- Arms, Fury, Protection
}
