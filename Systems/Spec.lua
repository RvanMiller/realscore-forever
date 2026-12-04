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

-- Returns the player's talent trees in display order:
--   { { name = "Elemental", points = 31 }, ... }, or nil if unreadable.
function ns:GetPlayerTalentTrees()
    local T = C_Traits
    if type(T) ~= "table" then return nil end
    local configID = ActiveConfigID()
    if not configID then return nil end

    local config = ns.Call(T.GetConfigInfo, configID)
    local treeID = type(config) == "table" and type(config.treeIDs) == "table" and ns.Num(config.treeIDs[1])
    if not treeID then return nil end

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

    -- Add each talent node's spent ranks to its group.
    local nodeIDs = ns.Call(T.GetTreeNodes, treeID)
    if type(nodeIDs) ~= "table" then return nil end
    for _, nodeID in ipairs(nodeIDs) do
        local info = ns.Call(T.GetNodeInfo, configID, nodeID)
        if type(info) == "table" and info.isVisible ~= false and type(info.groupIDs) == "table" then
            local rank = ns.Num(info.ranksPurchased) or 0
            if rank <= 0 then rank = ns.Num(info.activeRank) or 0 end
            if rank > 0 then
                for _, groupID in ipairs(info.groupIDs) do
                    local tree = byGroup[groupID]
                    if tree then
                        tree.points = tree.points + rank
                        break
                    end
                end
            end
        end
    end
    return trees
end

-- Returns { class = "SHAMAN", trees = {...} or nil, tree = index or nil, name = "Elemental" or nil }.
-- `tree` is nil when no points are spent or two trees tie for the most.
function ns:GetPlayerSpec()
    local _, classToken = UnitClass("player")
    local spec = { class = classToken, trees = self:GetPlayerTalentTrees() }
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
    return table.concat(points, "/")
end

local function CheckSpec()
    checkPending = false
    local spec = ns:GetPlayerSpec()
    local signature = Signature(spec)
    if signature == lastSignature then return end
    lastSignature = signature
    ns:Debug("Talents changed: " .. signature .. ", spec " .. tostring(spec.name or "none"))
    if ns.OnPlayerChanged then ns:OnPlayerChanged("spec") end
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
