-- RealScore: adds RealScore and Gear Score to player tooltips.
-- Your own score comes from ns.playerResult. Other players need an inspect:
-- on mouseover RealScore inspects them (out of combat, at most one request
-- every INSPECT_INTERVAL seconds) and keeps the result for this session.
local _, ns = ...

local INSPECT_INTERVAL = 2      -- seconds between automatic inspects
local REFRESH_AFTER = 10 * 60   -- re-inspect cached players after this many seconds

local lastInspect = 0

local function AddLines(tooltip, realScore, specName, gearScore)
    if realScore then
        local label = "RealScore" .. (specName and (" (" .. specName .. ")") or "")
        tooltip:AddDoubleLine(label, realScore, 1, 0.82, 0, 1, 1, 1)
    end
    if ns.db.showGearScore and gearScore then
        tooltip:AddDoubleLine("GearScore", gearScore, 1, 0.82, 0, 1, 1, 1)
    end
    tooltip:Show() -- resize to fit the new lines
end

-- The unit token of the tooltip's unit, if readable.
local function TooltipUnit(tooltip)
    local ok, _, unit = pcall(tooltip.GetUnit, tooltip)
    if ok and type(unit) == "string" and not ns.IsSecret(unit) then return unit end
    return nil
end

local function CanAutoInspect(unit)
    if not ns.db.tooltipInspect then return false end
    if InCombatLockdown() or ns:IsInspecting() then return false end
    if InspectFrame and InspectFrame:IsShown() then return false end -- don't disturb the inspect window
    if GetTime() - lastInspect < INSPECT_INTERVAL then return false end
    return not ns.IsFalse(ns.Call(CanInspect, unit))
end

local function InspectForTooltip(unit, key)
    lastInspect = GetTime()
    ns:Debug("Inspecting for tooltip: " .. key)
    ns:GetUnitScore(unit, nil, function(result)
        if result.error then
            ns:Debug("Tooltip inspect failed: " .. result.error)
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

local function OnUnitTooltip(tooltip)
    if not ns.db or not ns.db.showUnitTooltip or tooltip ~= GameTooltip then return end
    local unit = TooltipUnit(tooltip)
    if not unit or not ns.IsTrue(ns.Call(UnitIsPlayer, unit)) then return end

    if ns.IsPlayerUnit(unit) then
        local result = ns.playerResult
        if result then
            AddLines(tooltip, result.score and result.score.total, result.spec and result.spec.name, result.gearScore)
        end
        return
    end

    local key = ns.UnitKey(unit)
    if not key then return end -- name and GUID hidden: can't tell who this is
    local entry = ns.scoreCache[key]
    if entry then
        AddLines(tooltip, entry.realScore, entry.specName, entry.gearScore)
    end
    if (not entry or GetTime() - entry.time > REFRESH_AFTER) and CanAutoInspect(unit) then
        InspectForTooltip(unit, key)
    end
end

ns.AddTooltipPostCall("Unit", "OnTooltipSetUnit", OnUnitTooltip)
