-- RealScore: what a unit's talents add to the stats milestones use
-- (hit and defense).
--
-- Read from each learned talent's description, so it works for every class
-- without a list of talent IDs:
--   "...chance to hit with melee attacks and spells by 1%"     -> hit
--   "...hit chance by 3%"                                      -> hit
--   "...chance for enemies to resist your Shadow spells by 2%" -> hit
--   "Increases your Defense skill by 2"                        -> defense
-- WoW Forever normalized hit chance: melee, ranged and spell hit are one
-- stat, so a talent's hit counts for every attack, whatever its text names
-- (confirmed: a Restoration Shaman talent described for spells counts for
-- melee hit on the character sheet).
-- English descriptions only for now: in other languages talents add nothing
-- (gear still counts, and your own rank uses the game's numbers anyway).
local _, ns = ...

local STATS = { "HIT", "DEF" }
local MAX_PER_TALENT = { HIT = 20, DEF = 50 } -- ignore misreadings

-- [entryID .. ":" .. rank] = bonus table, or false for "adds nothing".
-- Descriptions never change, so this is kept for the session.
local parsed = {}

local function Readable(text)
    return type(text) == "string" and not ns.IsSecret(text) and text ~= "" and text or nil
end

local function EntryOf(info)
    local entryID = type(info.activeEntry) == "table" and ns.Num(info.activeEntry.entryID)
    if entryID then return entryID end
    return type(info.entryIDs) == "table" and ns.Num(info.entryIDs[1]) or nil
end

-- Spell ID and name of a talent entry.
local function SpellOf(configID, entryID)
    local entry = ns.Call(C_Traits.GetEntryInfo, configID, entryID)
    local definitionID = type(entry) == "table" and ns.Num(entry.definitionID)
    if not definitionID then return nil end
    local definition = ns.Call(C_Traits.GetDefinitionInfo, definitionID)
    if type(definition) ~= "table" then return nil end
    local spellID = ns.Num(definition.spellID) or ns.Num(definition.overriddenSpellID)
    local name = Readable(definition.overrideName)
    if not name and spellID then
        name = Readable(ns.Call(C_Spell and C_Spell.GetSpellName, spellID))
            or Readable((ns.Call(GetSpellInfo, spellID)))
    end
    return spellID, name
end

-- A talent's description at a rank. Returns text, and whether the text is
-- already for that rank (else it is for one rank, and values are multiplied).
-- nil if the description isn't loaded yet (it is requested for next time).
local function Description(entryID, rank, spellID)
    local text = Readable(ns.Call(C_Traits.GetTraitDescription, entryID, rank))
    if text then return text, true end
    if not spellID then return nil end
    text = Readable(ns.Call(C_Spell and C_Spell.GetSpellDescription, spellID))
        or Readable(ns.Call(GetSpellDescription, spellID))
    if text then return text, false end
    ns.Call(C_Spell and C_Spell.RequestLoadSpellData, spellID)
    return nil
end

-- Phrases that introduce a hit bonus. Its value is the first percent after
-- the phrase, not the first in the sentence: Nature's Reach (Druid) reads
-- "range ... by 10% and improves your chance to hit by 2%".
local HIT_PHRASES = { "chance to hit", "hit chance", "resist your" }

-- The hit percents in one sentence, each counted once.
local function HitPercents(sentence)
    local values, used = {}, {}
    for _, phrase in ipairs(HIT_PHRASES) do
        local init = 1
        while true do
            local s, e = sentence:find(phrase, init, true)
            if not s then break end
            init = e + 1
            local p, _, value = sentence:find("(%d+%.?%d*)%%", e + 1)
            if p and not used[p] then
                local between = sentence:sub(e + 1, p - 1)
                local ok = not between:find("critical", 1, true)
                if phrase == "hit chance" then
                    ok = ok and not sentence:sub(1, s - 1):find("critical%s*$") -- "critical hit chance"
                elseif phrase == "chance to hit" then
                    ok = ok and not between:find("^%s*you") -- "chance to hit you" (defensive)
                else
                    ok = ok and between:find("spell", 1, true) ~= nil -- "resist your Shadow spells"
                end
                if ok then
                    used[p] = true
                    values[#values + 1] = tonumber(value)
                end
            end
        end
    end
    return values
end

-- Abilities whose talents add hit for that ability only, not for attacks:
-- that hit isn't on the character sheet and doesn't fill the hit cap.
-- Survival Tactics (Hunter) gives hit to traps and Feign Death.
local ABILITY_ONLY = { "trap", "feign death" }

-- Whether a sentence's hit applies only to the abilities above.
local function AbilityOnly(sentence)
    for _, ability in ipairs(ABILITY_ONLY) do
        if sentence:find(ability, 1, true) then return true end
    end
    return false
end

-- Bonuses one description gives: { HIT = n, DEF = n } (only those found).
local function ParseDescription(text)
    local bonus = {}
    local function Add(stat, value)
        if value then bonus[stat] = (bonus[stat] or 0) + value end
    end
    -- Sentence by sentence (a period followed by a space; "1.5%" stays whole).
    for sentence in (text:lower() .. ". "):gmatch("(.-)[%.\n]%s") do
        if not AbilityOnly(sentence) then
            for _, value in ipairs(HitPercents(sentence)) do Add("HIT", value) end
        end
        Add("DEF", tonumber(sentence:match("defense skill by (%d+)") or sentence:match("defense by (%d+)")))
    end
    return bonus
end

-- The bonuses of one learned talent (cached), false if none, or nil if its
-- description isn't loaded yet.
local function TalentBonus(info, rank, configID)
    local entryID = EntryOf(info)
    if not entryID then return false end
    local key = entryID .. ":" .. rank
    if parsed[key] ~= nil then return parsed[key] end

    local spellID, name = SpellOf(configID, entryID)
    local text, forRank = Description(entryID, rank, spellID)
    if not text then return nil end
    local bonus = ParseDescription(text)
    if next(bonus) then
        for _, stat in ipairs(STATS) do
            if bonus[stat] then
                bonus[stat] = math.min(bonus[stat] * (forRank and 1 or rank), MAX_PER_TALENT[stat])
            end
        end
        bonus.name, bonus.rank = name or ("talent " .. entryID), rank
    else
        bonus = false
    end
    parsed[key] = bonus
    return bonus
end

-- For /realscore diag: every learned talent with its raw descriptions and
-- what was read from them, or nil if the talents can't be read:
--   { { name, rank, entryID, spellID, traitText, spellText, bonus }, ... }
function ns:TalentDiagnostics(unit)
    local list = {}
    local readable = ns:ForEachTalent(unit, function(info, rank, configID)
        local d = { rank = rank, entryID = EntryOf(info) }
        if d.entryID then
            d.spellID, d.name = SpellOf(configID, d.entryID)
            d.traitText = Readable(ns.Call(C_Traits.GetTraitDescription, d.entryID, rank))
            if d.spellID then
                d.spellText = Readable(ns.Call(C_Spell and C_Spell.GetSpellDescription, d.spellID))
                    or Readable(ns.Call(GetSpellDescription, d.spellID))
            end
            local text = d.traitText or d.spellText
            d.bonus = text and ParseDescription(text) or nil
        end
        list[#list + 1] = d
    end)
    return readable and list or nil
end

-- What a unit's talents add, or nil if its talents can't be read:
--   { HIT, DEF,                           totals
--     talents = { { name, rank, HIT?, DEF? }, ... },
--     unloaded = n }                      descriptions not loaded yet
-- For anyone but the player, call while the inspect data is still there.
function ns:GetTalentBonuses(unit)
    local result = { HIT = 0, DEF = 0, talents = {}, unloaded = 0 }
    local readable = ns:ForEachTalent(unit, function(info, rank, configID)
        local bonus = TalentBonus(info, rank, configID)
        if bonus == nil then
            result.unloaded = result.unloaded + 1
        elseif bonus then
            for _, stat in ipairs(STATS) do result[stat] = result[stat] + (bonus[stat] or 0) end
            result.talents[#result.talents + 1] = bonus
        end
    end)
    return readable and result or nil
end

-- [entryID] = talent name, once it could be read.
local names = {}

local function TalentName(info, configID)
    local entryID = EntryOf(info)
    if not entryID then return nil end
    if not names[entryID] then
        local _, name = SpellOf(configID, entryID)
        names[entryID] = name
    end
    return names[entryID]
end

-- The talents named in `wanted` ({ [English name] = anything }) that a unit
-- has learned: { [name] = rank } (empty if wanted is nil), or nil if its
-- talents can't be read. For anyone but the player, call while the inspect
-- data is still there.
local function NamedTalents(unit, wanted)
    local learned = {}
    if not wanted then return learned end
    local readable = ns:ForEachTalent(unit, function(info, rank, configID)
        local name = TalentName(info, configID)
        if name and wanted[name] then learned[name] = rank end
    end)
    return readable and learned or nil
end

-- The talents in ns.TALENT_WEIGHTS that a unit has learned (see NamedTalents).
function ns:GetWeightTalents(unit, class)
    return NamedTalents(unit, class and ns.TALENT_WEIGHTS[class])
end

-- The talents the Healing readiness milestone uses (ns.HEALER_TALENTS) that a
-- unit has learned (see NamedTalents).
function ns:GetHealerTalents(unit, class)
    return NamedTalents(unit, class and ns.HEALER_TALENTS[class])
end

-- Every talent a unit has learned, for the inspect log (Systems/Log.lua):
--   { { name, rank, entryID, groupID }, ... }, or nil if its talents can't be
-- read. groupID is the talent tree (spec.trees[i].groupID). name is nil if
-- the spell couldn't be read. For anyone but the player, call while the
-- inspect data is still there.
function ns:GetLearnedTalents(unit)
    local list = {}
    local readable = ns:ForEachTalent(unit, function(info, rank, configID)
        local groupIDs = type(info.groupIDs) == "table" and info.groupIDs or {}
        list[#list + 1] = {
            name = TalentName(info, configID), rank = rank,
            entryID = EntryOf(info), groupID = ns.Num(groupIDs[1]),
        }
    end)
    return readable and list or nil
end
