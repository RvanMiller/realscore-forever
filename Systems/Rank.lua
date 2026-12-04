-- RealScore: Gear Rank, 0-5 stars for gear milestones (Data/Ranks.lua).
-- Milestone targets: the defaults for the spec's role, with the user's own
-- values (RealScoreDB.milestoneTargets[CLASS][tree][id]) on top.
local _, ns = ...
local L = ns.L

local STAR_TEXTURE = "Interface\\TargetingFrame\\UI-RaidTargetingIcon_1"

-- The spec's role (melee, ranged, caster, tank, healer), or nil.
function ns.SpecRole(spec)
    local roles = spec and spec.tree and ns.SPEC_ROLES[spec.class]
    return roles and roles[spec.tree] or nil
end

-- The user's target changes for a class/tree, or nil. create = make the table.
function ns.GetMilestoneOverrides(class, tree, create)
    local node = ns.db
    for _, key in ipairs({ "milestoneTargets", class, tree }) do
        if not node[key] then
            if not create then return nil end
            node[key] = {}
        end
        node = node[key]
    end
    return node
end

-- Call after changing targets: others' cached ranks used the old targets.
function ns.MilestonesChanged()
    wipe(ns.scoreCache)
    ns:RefreshPlayerScore()
    ns:Fire("SETTINGS_CHANGED")
end

-- The milestones that apply to a spec, and its role:
--   { { milestone, target, default }, ... }, role
function ns.SpecMilestones(spec)
    local role = ns.SpecRole(spec)
    local list = {}
    if not role then return list, nil end
    local overrides = ns.GetMilestoneOverrides(spec.class, spec.tree)
    for _, milestone in ipairs(ns.MILESTONES) do
        local default = milestone.targets[role]
        if default then
            list[#list + 1] = {
                milestone = milestone,
                target = overrides and overrides[milestone.id] or default,
                default = default,
            }
        end
    end
    return list, role
end

-- Each RealScore stat summed over a gear scan.
function ns.GearStatTotals(scan)
    local totals = {}
    for _, item in ipairs(scan.items) do
        for name, value in pairs((ns.ItemScoreStats(item.stats, item.slot))) do
            totals[name] = (totals[name] or 0) + value
        end
    end
    return totals
end

local function Round(value)
    return math.floor(value * 100 + 0.5) / 100
end

-- Gear Rank for a spec and a gear scan, or nil if the spec has no milestones.
-- context: { talents = ns:GetTalentBonuses(unit) or nil, isPlayer, level }
-- Returns:
--   { stars, max, role, incomplete, talentsUnread,
--     milestones = { { milestone, target, default, amount, done,
--                      parts = { gear, base, talents, game } }, ... } }
-- amount, target and parts are in shown units (8 = 8% hit). amount is the
-- game's own total for the player (parts.game), else base + gear + talents.
-- incomplete: some talent descriptions weren't loaded yet, so amounts may be low.
function ns.GearRank(spec, scan, context)
    context = context or {}
    local list, role = ns.SpecMilestones(spec)
    if #list == 0 then return nil end
    local totals = ns.GearStatTotals(scan)
    local talents = context.talents
    local level = context.level or 60
    local rank = {
        stars = 0, max = ns.RANK_MAX_STARS, role = role, milestones = list,
        incomplete = talents and talents.unloaded > 0 or false, -- try again shortly
        talentsUnread = not talents,                            -- amounts are gear only
    }
    for _, entry in ipairs(list) do
        local milestone = entry.milestone
        local gear = totals[milestone.stat] or 0
        for _, stat in ipairs(milestone.roleStats and milestone.roleStats[role] or {}) do
            gear = gear + (totals[stat] or 0)
        end
        local parts = {
            gear = Round(gear / milestone.scale),
            base = milestone.base and milestone.base(level) or 0,
            talents = talents and milestone.talent and milestone.talent(talents, role) or nil,
        }
        local sum = Round(parts.base + parts.gear + (parts.talents or 0))
        if context.isPlayer and milestone.game then
            local game = milestone.game(role)
            -- Below what gear alone gives means the game reports something else: ignore it.
            if game and game >= parts.base + parts.gear - 0.05 then parts.game = Round(game) end
        end
        entry.parts = parts
        entry.amount = parts.game or sum
        entry.done = entry.amount >= entry.target
        if entry.done then rank.stars = rank.stars + 1 end
    end
    if context.isPlayer then rank.incomplete = false end -- the game's numbers are complete
    return rank
end

-- ------------------------------------------------------------
-- Display
-- ------------------------------------------------------------

-- Stars as inline textures: earned ones gold, the rest dark. size 0 = text height.
function ns.StarsText(stars, size)
    size = size or 0
    local max = ns.RANK_MAX_STARS
    stars = math.max(0, math.min(stars or 0, max))
    local earned = "|T" .. STAR_TEXTURE .. ":" .. size .. "|t"
    local empty = "|T" .. STAR_TEXTURE .. ":" .. size .. ":" .. size .. ":0:0:16:16:0:16:0:16:60:60:60|t"
    return earned:rep(stars) .. empty:rep(max - stars)
end

-- "Hit cap", translated.
function ns.MilestoneLabel(milestone)
    return L[milestone.label]
end

-- Progress of one milestone entry of a rank: "8.6% / 8%", "430 / 440 defense".
function ns.MilestoneProgress(entry)
    local suffix = L[entry.milestone.suffix]
    local amount = ns.FormatNumber(entry.amount)
    if suffix == "%" then amount = amount .. "%" end
    return amount .. " / " .. ns.FormatNumber(entry.target) .. suffix
end
