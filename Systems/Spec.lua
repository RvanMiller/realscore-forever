-- RealScore: specialization detection.
--
-- WoW Forever has no real per-spec specializations: C_SpecializationInfo
-- reports one class-wide spec (e.g. ID 1489 "Shaman"). Talents use the modern
-- trait system (C_Traits): one tree per class, with the three classic talent
-- trees (e.g. Elemental / Enhancement / Restoration) as groups inside it.
-- The spec is the tree with the most points spent. The old talent API
-- (GetTalentTabInfo etc.) does not exist in this client.
local _, ns = ...

-- Config ID of the active talent loadout (follows dual spec).
local function ActiveConfigID()
    local id = ns.Num(ns.Call(C_ClassTalents and C_ClassTalents.GetActiveConfigID))
    if id then return id end
    local S = C_SpecializationInfo
    local group = ns.Num(ns.Call(S and S.GetActiveSpecGroup))
    if group then
        return ns.Num(ns.Call(S.GetCombatConfigIDForSpecGroup, group))
    end
end

-- Config ID that holds the talents of the player being inspected.
local INSPECT_CONFIG_ID = (Constants and Constants.TraitConsts and Constants.TraitConsts.INSPECT_TRAIT_CONFIG_ID) or -1

-- The talent config and tree of a unit, or nil if unreadable.
local function TalentConfig(unit)
    if type(C_Traits) ~= "table" then return nil end
    local configID
    if ns.IsPlayerUnit(unit) then
        configID = ActiveConfigID()
    else
        configID = INSPECT_CONFIG_ID
    end
    if not configID then return nil end
    local config = ns.Call(C_Traits.GetConfigInfo, configID)
    local treeID = type(config) == "table" and type(config.treeIDs) == "table" and ns.Num(config.treeIDs[1])
    if not treeID then return nil end
    return configID, treeID
end

-- Calls fn(nodeInfo, rank, configID) for each talent with points spent.
-- Returns false if the talents can't be read. For anyone but the player, the
-- unit must have been inspected (ns:InspectUnit).
function ns:ForEachTalent(unit, fn)
    local configID, treeID = TalentConfig(unit)
    if not configID then return false end
    local nodeIDs = ns.Call(C_Traits.GetTreeNodes, treeID)
    if type(nodeIDs) ~= "table" then return false end
    for _, nodeID in ipairs(nodeIDs) do
        local info = ns.Call(C_Traits.GetNodeInfo, configID, nodeID)
        if type(info) == "table" and info.isVisible ~= false then
            local rank = ns.Num(info.ranksPurchased) or 0
            if rank <= 0 then rank = ns.Num(info.activeRank) or 0 end
            if rank > 0 then fn(info, rank, configID) end
        end
    end
    return true
end

-- Returns a unit's talent trees in display order:
--   { { name = "Elemental", points = 31 }, ... }, or nil if unreadable.
-- For anyone but the player, the unit must have been inspected (ns:InspectUnit).
function ns:GetTalentTrees(unit)
    local T = C_Traits
    local configID, treeID = TalentConfig(unit)
    if not configID then return nil end

    -- The tree's groups are the classic talent trees.
    local displays = ns.Call(T.GetGroupDisplayInfoByTreeID, treeID)
    if type(displays) ~= "table" then return nil end
    local trees, byGroup = {}, {}
    for _, d in ipairs(displays) do
        local groupID = type(d) == "table" and ns.Num(d.groupID)
        if groupID then
            local name = d.displayName
            if type(name) ~= "string" or ns.IsSecret(name) or name == "" then name = nil end
            trees[#trees + 1] = { groupID = groupID, order = ns.Num(d.orderIndex) or #trees, name = name, points = 0 }
        end
    end
    if #trees == 0 then return nil end
    table.sort(trees, function(a, b) return a.order < b.order end)
    for _, tree in ipairs(trees) do byGroup[tree.groupID] = tree end

    -- Add each talent's spent ranks to its group.
    local readable = self:ForEachTalent(unit, function(info, rank)
        for _, groupID in ipairs(type(info.groupIDs) == "table" and info.groupIDs or {}) do
            local tree = byGroup[groupID]
            if tree then
                tree.points = tree.points + rank
                break
            end
        end
    end)
    if not readable then return nil end
    return trees
end

-- Returns { class = "SHAMAN", trees = {...} or nil, tree = index or nil, name = "Elemental" or nil }.
-- `tree` is nil when no points are spent, two trees tie for the most, or the
-- talents can't be read.
function ns:GetUnitSpec(unit)
    local _, classToken = ns.Call(UnitClass, unit)
    if type(classToken) ~= "string" or ns.IsSecret(classToken) then classToken = nil end
    local spec = { class = classToken, trees = self:GetTalentTrees(unit) }
    if not spec.trees then return spec end

    local best, tied
    for i, tree in ipairs(spec.trees) do
        if tree.points > 0 then
            if not best or tree.points > spec.trees[best].points then
                best, tied = i, false
            elseif tree.points == spec.trees[best].points then
                tied = true
            end
        end
    end
    if best and not tied then
        spec.tree = best
        spec.name = spec.trees[best].name
    end
    return spec
end

function ns:GetPlayerSpec()
    return self:GetUnitSpec("player")
end

-- Makes a spec use another talent tree ("score as if Elemental"): for testing
-- other specs, or when an inspected player's talents can't be read.
function ns.SetSpecTree(spec, tree)
    spec.tree = tree
    spec.name = (spec.trees and spec.trees[tree] and spec.trees[tree].name)
        or (ns.TREE_NAMES[spec.class] and ns.TREE_NAMES[spec.class][tree])
    spec.overridden = true
end

-- Talent changes and dual-spec swaps. Not every client has every event,
-- so register only the ones that exist.
local SPEC_EVENTS = {
    "TRAIT_CONFIG_UPDATED",
    "ACTIVE_COMBAT_CONFIG_CHANGED",
    "PLAYER_TALENT_UPDATE",
    "PLAYER_SPECIALIZATION_CHANGED",
    "ACTIVE_TALENT_GROUP_CHANGED",
}

-- A talent change fires several of these events at once, so they are
-- collected for a moment and handled together, and only an actual change
-- in the trees' points is reported.
local CHECK_DELAY = 0.3
local checkPending = false
local lastSignature

local function Signature(spec)
    if not spec.trees then return "unreadable" end
    local points = {}
    for i, tree in ipairs(spec.trees) do points[i] = tree.points end
    -- Talents that change weights (ns.TALENT_WEIGHTS) can be learned without
    -- changing any tree's points, by moving points within a tree.
    local weightTalents = {}
    for name, rank in pairs(ns:GetWeightTalents("player", spec.class) or {}) do
        weightTalents[#weightTalents + 1] = name .. " " .. rank
    end
    table.sort(weightTalents)
    return table.concat(points, "/") .. (#weightTalents > 0 and (", " .. table.concat(weightTalents, ", ")) or "")
end

local function CheckSpec()
    checkPending = false
    local spec = ns:GetPlayerSpec()
    local signature = Signature(spec)
    if signature == lastSignature then return end
    lastSignature = signature
    ns:Debug("Talents changed: " .. signature .. ", spec " .. tostring(spec.name or "none"))
    ns:Fire("PLAYER_CHANGED", "spec")
end

local function OnSpecChanged(_, unit)
    -- Some of these events pass a unit, others pass IDs or nothing.
    if type(unit) == "string" and unit ~= "player" then return end
    if checkPending then return end
    checkPending = true
    C_Timer.After(CHECK_DELAY, CheckSpec)
end

for _, event in ipairs(SPEC_EVENTS) do
    ns[event] = OnSpecChanged
    ns:RegisterEventIfValid(event)
end
