-- RealScore: stat weights per specialization.
-- Shape: ns.Weights[specID][STAT_KEY] = weight
--   specID   : WoW Forever uses retail-style specs (C_SpecializationInfo.GetSpecialization
--              -> GetSpecializationInfo(index) returns the ID). The old talent-tree API
--              (GetTalentTabInfo etc.) does not exist in this client.
--   STAT_KEY : C_Item.GetItemStats keys, e.g. "ITEM_MOD_STRENGTH_SHORT" (same in every locale)
-- Weights are empty placeholders until researched (see PLAN.md, Phase 2).
-- Spec IDs are the retail ones; check any of them in-game with /dump GetSpecializationInfoByID(id)
local _, ns = ...

ns.Weights = {
    -- Druid
    [102] = {}, -- Balance
    [103] = {}, -- Feral
    [104] = {}, -- Guardian
    [105] = {}, -- Restoration
    -- Hunter
    [253] = {}, -- Beast Mastery
    [254] = {}, -- Marksmanship
    [255] = {}, -- Survival
    -- Mage
    [62]  = {}, -- Arcane
    [63]  = {}, -- Fire
    [64]  = {}, -- Frost
    -- Paladin
    [65]  = {}, -- Holy
    [66]  = {}, -- Protection
    [70]  = {}, -- Retribution
    -- Priest
    [256] = {}, -- Discipline
    [257] = {}, -- Holy
    [258] = {}, -- Shadow
    -- Rogue
    [259] = {}, -- Assassination
    [260] = {}, -- Combat/Outlaw
    [261] = {}, -- Subtlety
    -- Shaman
    [262] = {}, -- Elemental
    [263] = {}, -- Enhancement
    [264] = {}, -- Restoration
    -- Warlock
    [265] = {}, -- Affliction
    [266] = {}, -- Demonology
    [267] = {}, -- Destruction
    -- Warrior
    [71]  = {}, -- Arms
    [72]  = {}, -- Fury
    [73]  = {}, -- Protection
}
