-- RealScore: adds RealScore and Gear Score to player tooltips.
-- Your own score comes from ns.playerResult. Other players' come from an
-- inspect (on mouseover: out of combat, at most one request every
-- INSPECT_INTERVAL seconds, kept for this session) or, for RealScore users,
-- from the score their addon shared (Systems/Share.lua). An inspected score
-- is preferred; a fresh shared score saves the inspect.
local _, ns = ...
local L = ns.L

local INSPECT_INTERVAL = 2      -- seconds between automatic inspects
local REFRESH_AFTER = 10 * 60   -- re-check players after this many seconds
local INCOMPLETE_REFRESH = 5    -- re-check sooner if talent text was missing (no stars yet)
local RETRY_DELAY = 0.25        -- while an inspect has to wait, check again this often

local lastInspect = 0

-- entry: { realScore, enchantScore, specName, gearScore, stars, rank, class, tree, incomplete } (any may be nil)
-- Holding the details key adds what enchants give (shared scores don't
-- carry it), each milestone and how it adds up.
local function AddLines(tooltip, entry, shared)
    local showDetails = ns.DetailsKeyDown()
    if entry.realScore then
        local details = {}
        if entry.specName then details[#details + 1] = entry.specName end
        if shared then details[#details + 1] = L["shared"] end
        local label = "RealScore" .. (#details > 0 and (" (" .. table.concat(details, ", ") .. ")") or "")
        tooltip:AddDoubleLine(label, ns.RealScoreText(entry.realScore, entry.enchantScore, showDetails),
            1, 0.82, 0, 1, 1, 1)
    end
    if ns.db.showGearRank then
        ns.AddGearRankLines(tooltip, entry, showDetails, showDetails, 1, 0.82, 0)
    end
    if ns.db.showGearScore and entry.gearScore then
        tooltip:AddDoubleLine("GearScore", entry.gearScore, 1, 0.82, 0, 1, 1, 1)
    end
    tooltip:Show() -- resize to fit the new lines
end

-- The unit token of the tooltip's unit, if readable.
local function TooltipUnit(tooltip)
    local ok, _, unit = pcall(tooltip.GetUnit, tooltip)
    if ok and type(unit) == "string" and not ns.IsSecret(unit) then return unit end
    return nil
end

-- Whether a cached or shared entry is missing or old enough to inspect again.
local function NeedsInspect(entry, shared)
    local newest = entry or shared
    if not newest then return true end
    local age = GetTime() - newest.time
    return age > REFRESH_AFTER or (newest.incomplete and age > INCOMPLETE_REFRESH) or false
end

local function CanAutoInspect(unit)
    if InCombatLockdown() then return false end
    -- Not while our own inspect runs, the inspect window is open, or the game
    -- or another addon inspected recently.
    if not ns:CanInspectQuietly() then return false end
    if GetTime() - lastInspect < INSPECT_INTERVAL then return false end
    return not ns.IsFalse(ns.Call(CanInspect, unit))
end

local function Matches(unit, candidate)
    return ns.IsTrue(ns.Call(UnitIsUnit, unit, candidate))
end

-- "mouseover" stops pointing at the player as soon as the mouse moves on,
-- which would throw away an inspect still loading their gear. Use a token
-- that stays theirs if there is one: group member, target, focus, nameplate.
local function StableUnit(unit)
    if unit ~= "mouseover" then return unit end
    if IsInRaid and IsInRaid() then
        for i = 1, (GetNumGroupMembers and GetNumGroupMembers() or 0) do
            if Matches(unit, "raid" .. i) then return "raid" .. i end
        end
    elseif IsInGroup and IsInGroup() then
        for i = 1, 4 do
            if Matches(unit, "party" .. i) then return "party" .. i end
        end
    end
    if Matches(unit, "target") then return "target" end
    if Matches(unit, "focus") then return "focus" end
    for i = 1, 40 do
        local token = "nameplate" .. i
        if Matches(unit, token) then return token end
    end
    return unit
end

local TryInspect

-- The player whose tooltip is up now, if they still need an inspect.
local function RetryShownUnit()
    if not GameTooltip:IsShown() then return end
    local unit = TooltipUnit(GameTooltip)
    if not unit or ns.IsPlayerUnit(unit) or not ns.IsTrue(ns.Call(UnitIsPlayer, unit)) then return end
    local key = ns.UnitKey(unit)
    if not key or not NeedsInspect(ns.scoreCache[key], ns.GetSharedScore(unit)) then return end
    TryInspect(unit, key)
end

-- One timer at a time; it rechecks whoever's tooltip is up when it fires.
local retryTimer
local function ScheduleRetry()
    if retryTimer then return end
    retryTimer = C_Timer.NewTimer(RETRY_DELAY, function()
        retryTimer = nil
        RetryShownUnit()
    end)
end

local function InspectForTooltip(unit, key)
    lastInspect = GetTime()
    ns:Debug("Inspecting for tooltip: " .. key .. " (" .. unit .. ")")
    ns:GetUnitScore(StableUnit(unit), nil, function(result)
        if result.error then
            ns:Debug("Tooltip inspect failed: " .. result.error)
            ScheduleRetry() -- try again if their tooltip is still up
            return
        end
        -- Still showing the same player? Rebuild the tooltip to add the score.
        if GameTooltip:IsShown() then
            local shown = TooltipUnit(GameTooltip)
            if shown and ns.UnitKey(shown) == key then
                GameTooltip:SetUnit(shown)
            end
        end
    end)
end

-- Inspects now if allowed; otherwise (busy, just inspected someone, in
-- combat, too far away) checks again shortly while the tooltip stays up,
-- instead of waiting for the next mouseover.
function TryInspect(unit, key)
    if not ns.db.tooltipInspect then return end
    if CanAutoInspect(unit) then
        InspectForTooltip(unit, key)
    else
        ScheduleRetry()
    end
end

local function OnUnitTooltip(tooltip)
    if not ns.db or not ns.db.showUnitTooltip or tooltip ~= GameTooltip then return end
    local unit = TooltipUnit(tooltip)
    if not unit or not ns.IsTrue(ns.Call(UnitIsPlayer, unit)) then return end

    if ns.IsPlayerUnit(unit) then
        local result = ns.playerResult
        if result then
            AddLines(tooltip, {
                realScore = result.score and result.score.total,
                enchantScore = result.score and result.score.enchants,
                specName = result.spec and result.spec.name,
                gearScore = result.gearScore,
                stars = result.rank and result.rank.stars,
                rank = result.rank,
                class = result.spec and result.spec.class,
                tree = result.spec and result.spec.tree,
            })
        end
        return
    end

    local key = ns.UnitKey(unit)
    if not key then return end -- name and GUID hidden: can't tell who this is
    local entry = ns.scoreCache[key]
    local shared = ns.GetSharedScore(unit)
    if entry then
        AddLines(tooltip, entry)
    elseif shared then
        AddLines(tooltip, shared, true)
    end
    if NeedsInspect(entry, shared) then TryInspect(unit, key) end
end

ns.AddTooltipPostCall("Unit", "OnTooltipSetUnit", OnUnitTooltip)

-- Another player's attunements arrived (their cached stars changed): rebuild
-- their tooltip if it is up.
ns:On("OTHER_ATTUNEMENTS", function(nameKey)
    if not (ns.db.showUnitTooltip and ns.db.showGearRank and GameTooltip:IsShown()) then return end
    local unit = TooltipUnit(GameTooltip)
    if unit and ns.UnitNameKey(unit) == nameKey and ns.IsTrue(ns.Call(UnitExists, unit)) then
        GameTooltip:SetUnit(unit)
    end
end)

-- Pressing or releasing the details key: rebuild a player tooltip that is up.
ns:On("DETAILS_KEY_CHANGED", function()
    if not (ns.db.showUnitTooltip and GameTooltip:IsShown()) then return end
    local unit = TooltipUnit(GameTooltip)
    -- A fading tooltip can name a "mouseover" that is gone; SetUnit would empty it.
    if unit and ns.IsTrue(ns.Call(UnitExists, unit)) and ns.IsTrue(ns.Call(UnitIsPlayer, unit)) then
        GameTooltip:SetUnit(unit)
    end
end)
