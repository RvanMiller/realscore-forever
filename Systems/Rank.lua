-- RealScore: Milestones, a star for each milestone reached (Data/Ranks.lua).
-- (Called Gear Rank in the code: ns.GearRank, rank, showGearRank.)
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
-- target and default are nil for a milestone with check(): ns.GearRank sets
-- them from the gear.
function ns.SpecMilestones(spec)
    local role = ns.SpecRole(spec)
    local list = {}
    if not role then return list, nil end
    local overrides = ns.GetMilestoneOverrides(spec.class, spec.tree)
    for _, milestone in ipairs(ns.MILESTONES) do
        local default = milestone.targets[role]
        if default then
            if milestone.check then default = nil end
            list[#list + 1] = {
                milestone = milestone,
                target = default and overrides and overrides[milestone.id] or default,
                default = default,
            }
        end
    end
    return list, role
end

-- How many milestones (stars) a role has; 0 for an unknown role.
function ns.RoleMilestoneCount(role)
    local count = 0
    for _, milestone in ipairs(ns.MILESTONES) do
        if role and milestone.targets[role] then count = count + 1 end
    end
    return count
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

-- Fills in amount and parts for a stat milestone entry (see ns.GearRank).
local function StatMilestone(entry, totals, role, talents, level, isPlayer)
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
    if isPlayer and milestone.game then
        local game = milestone.game(role)
        -- Below what gear alone gives means the game reports something else: ignore it.
        if game and game >= parts.base + parts.gear - 0.05 then parts.game = Round(game) end
    end
    entry.parts = parts
    entry.amount = parts.game or sum
end

-- Fills in amount, target, missing, unknown and done for a check() milestone entry.
local function CheckMilestone(entry, scan, context)
    entry.amount, entry.target, entry.missing, entry.info = entry.milestone.check(scan, context)
    entry.default = entry.target
    entry.unknown = entry.amount == nil or nil
    entry.done = entry.amount ~= nil and entry.amount >= entry.target
end

-- Milestones (the rank) for a spec and a gear scan, or nil if the spec has no milestones.
-- context: { talents = ns:GetTalentBonuses(unit) or nil, isPlayer, level,
--            attunements = { [id] = true/false } or nil (Systems/Attunements.lua),
--            healerTalents = ns:GetHealerTalents(unit, class) or nil }
-- (context.class is set to the spec's class here.)
-- Returns:
--   { stars, max, role, incomplete, talentsUnread,
--     milestones = { { milestone, target, default, amount, done, unknown,
--                      parts = { gear, base, talents, game }, missing, info }, ... } }
-- max: the number of milestones the role has. A milestone with check() has
-- missing (English labels) or info (its own details) instead of parts.
-- unknown: check() couldn't tell for this player (another player's
-- attunements): amount is nil, no star.
-- amount, target and parts are in shown units (8 = 8% hit). amount is the
-- game's own total for the player (parts.game), else base + gear + talents.
-- incomplete: some talent descriptions weren't loaded yet, so amounts may be low.
function ns.GearRank(spec, scan, context)
    context = context or {}
    local list, role = ns.SpecMilestones(spec)
    if #list == 0 then return nil end
    local totals = ns.GearStatTotals(scan)
    local talents = context.talents
    context.class = spec.class
    local level = context.level or 60
    local rank = {
        stars = 0, max = #list, role = role, milestones = list,
        incomplete = talents and talents.unloaded > 0 or false, -- try again shortly
        talentsUnread = not talents,                            -- amounts are gear only
    }
    for _, entry in ipairs(list) do
        if entry.milestone.check then
            CheckMilestone(entry, scan, context)
        else
            StatMilestone(entry, totals, role, talents, level, context.isPlayer)
            entry.done = entry.amount >= entry.target
        end
        if entry.done then rank.stars = rank.stars + 1 end
    end
    if context.isPlayer then rank.incomplete = false end -- the game's numbers are complete
    return rank
end

-- Checks a rank's attunement milestones (usesAttunements) again with
-- attunements that arrived after it was made (another player's, shared or
-- from their Attune addon), and recounts its stars.
function ns.UpdateRankAttunements(rank, attunements)
    rank.stars = 0
    for _, entry in ipairs(rank.milestones) do
        if entry.milestone.usesAttunements then
            CheckMilestone(entry, nil, { attunements = attunements })
        end
        if entry.done then rank.stars = rank.stars + 1 end
    end
end

-- ------------------------------------------------------------
-- Display
-- ------------------------------------------------------------

-- Stars as inline textures: earned ones gold, the rest of max dark.
-- max: the milestones the role has. size 0 = text height.
function ns.StarsText(stars, max, size)
    size = size or 0
    max = math.max(max or 0, stars or 0)
    stars = math.max(0, math.min(stars or 0, max))
    local earned = "|T" .. STAR_TEXTURE .. ":" .. size .. "|t"
    local empty = "|T" .. STAR_TEXTURE .. ":" .. size .. ":" .. size .. ":0:0:16:16:0:16:0:16:60:60:60|t"
    return earned:rep(stars) .. empty:rep(max - stars)
end

-- "Hit cap", translated.
function ns.MilestoneLabel(milestone)
    return L[milestone.label]
end

-- Progress of one milestone entry of a rank: "8.6% / 8%", "430 / 440 defense",
-- "unknown".
function ns.MilestoneProgress(entry)
    if entry.unknown then return L["unknown"] end
    local suffix = L[entry.milestone.suffix]
    local amount = ns.FormatNumber(entry.amount)
    if suffix == "%" then amount = amount .. "%" end
    return amount .. " / " .. ns.FormatNumber(entry.target) .. suffix
end

-- How a milestone entry's amount adds up, for tooltips:
-- "gear 6.6% + talents 2%", "base 300 + gear 120 + talents 10".
-- For your own rank the amount is the game's total, which also counts
-- buffs: that difference is added as its own term (gear includes enchants).
-- Milestones with showMissing list what is missing ("not attuned yet:
-- Onyxia's Lair"), and say why an unknown amount is unknown.
function ns.MilestoneBreakdown(entry)
    local milestone = entry.milestone
    if entry.unknown then
        return milestone.unknownText and L[milestone.unknownText] or nil
    end
    if milestone.breakdown then return milestone.breakdown(entry, false) end
    if milestone.showMissing and entry.missing and #entry.missing > 0 then
        local labels = {}
        for i, label in ipairs(entry.missing) do labels[i] = L[label] end
        return L[milestone.missingText] .. ": " .. table.concat(labels, ", ")
    end
    local parts = entry.parts
    if not parts then return nil end
    local percent = entry.milestone.suffix == "%" and "%" or ""
    local function Term(label, value)
        return L[label] .. " " .. ns.FormatNumber(value) .. percent
    end
    local terms = {}
    if parts.base > 0 then terms[#terms + 1] = Term("base", parts.base) end
    terms[#terms + 1] = Term("gear", parts.gear)
    if parts.talents then terms[#terms + 1] = Term("talents", parts.talents) end
    local text = table.concat(terms, " + ")
    if parts.game then
        local other = Round(parts.game - (parts.base + parts.gear + (parts.talents or 0)))
        if other > 0 then
            -- Without readable talents, the difference includes them too.
            text = text .. " + " .. Term(parts.talents and "buffs" or "other", other)
        elseif other < 0 then
            text = text .. " (" .. L["character sheet"] .. " " .. ns.FormatNumber(parts.game) .. percent .. ")"
        end
    end
    return text
end

-- Adds a line per milestone of a rank to a tooltip: its name and progress,
-- green when reached. withBreakdown: also how each amount adds up.
function ns.AddMilestoneLines(tooltip, rank, withBreakdown)
    local usesTalents = false -- stat milestones; Raid attunements doesn't depend on talents
    for _, entry in ipairs(rank.milestones or {}) do
        local shade = entry.done and 0.1 or 0.6
        local r, g, b = shade, entry.done and 1 or 0.6, shade
        tooltip:AddDoubleLine("  " .. ns.MilestoneLabel(entry.milestone), ns.MilestoneProgress(entry), r, g, b, r, g, b)
        local breakdown = withBreakdown and ns.MilestoneBreakdown(entry)
        if breakdown then tooltip:AddLine("      " .. breakdown, 0.5, 0.5, 0.5) end
        if entry.parts then usesTalents = true end
    end
    if withBreakdown and rank.talentsUnread and usesTalents then
        tooltip:AddLine("      " .. L["Talents couldn't be read: gear only."], 1, 0.5, 0)
    end
end

local function RoleText(role)
    return ns.ROLE_LABELS[role] and L[ns.ROLE_LABELS[role]] or nil
end

-- The Milestones lines of a tooltip. info: { class, tree, stars, rank, incomplete }
-- (a score result's rank, a cache entry or a shared score).
--   showMilestones: a line per milestone (needs info.rank)
--   details: also how each amount adds up, and the role in the label
--   r, g, b: the label's color
-- Shows as many stars as the role has milestones. Without stars, a line still
-- says when talent text is loading.
function ns.AddGearRankLines(tooltip, info, showMilestones, details, r, g, b)
    local role = ns.SpecRole(info)
    local roleText = role and RoleText(role)
    local label = L["Milestones"] .. (details and roleText and (" (" .. roleText .. ")") or "")
    if info.stars then
        local max = info.rank and info.rank.max or ns.RoleMilestoneCount(role)
        tooltip:AddDoubleLine(label, ns.StarsText(info.stars, max), r, g, b, 1, 1, 1)
        if info.rank and showMilestones then
            ns.AddMilestoneLines(tooltip, info.rank, details)
        elseif details then
            -- Shared scores carry only the star count.
            tooltip:AddLine("  " .. L["No milestone details in shared scores."], 0.5, 0.5, 0.5)
        end
    elseif info.incomplete then
        tooltip:AddDoubleLine(label, L["loading"], r, g, b, 0.5, 0.5, 0.5)
        if details then
            tooltip:AddLine("  " .. L["Talent descriptions are still loading: hover again in a few seconds."],
                0.5, 0.5, 0.5)
        end
    end
end
