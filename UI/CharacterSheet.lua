-- RealScore: shows the player's RealScore, Milestones and Gear Score on the
-- character sheet (bottom-left of the character model). Hovering shows the
-- breakdown and the milestones.
local _, ns = ...
local L = ns.L

local BREAKDOWN_LINES = 6 -- stats listed in the hover breakdown

local frame

local function SpecName(spec)
    if not spec or not spec.tree then return nil end
    return (spec.name or (L["Tree"] .. " " .. spec.tree))
end

-- Holding the details key shows what enchants add to the score, lists every
-- weighted stat (amount x weight = points) and how each milestone amount adds up.
local function ShowBreakdown(owner)
    local result = ns.playerResult
    if not result then return end
    local details = ns.DetailsKeyDown()
    GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
    GameTooltip:AddLine("RealScore")

    local score = result.score
    if score then
        GameTooltip:AddDoubleLine(SpecName(result.spec) or "",
            ns.RealScoreText(score.total, score.enchants, details), 1, 1, 1, 1, 0.82, 0)
        local names = {}
        for name in pairs(score.points) do names[#names + 1] = name end
        table.sort(names, function(a, b) return score.points[a] > score.points[b] end)
        for i = 1, details and #names or math.min(#names, BREAKDOWN_LINES) do
            local name = names[i]
            local points = math.floor(score.points[name] + 0.5)
            local value = details and (ns.FormatNumber(score.amounts[name]) .. " x "
                .. tostring(result.weights[name]) .. " = " .. points) or points
            GameTooltip:AddDoubleLine("  " .. ns.ScoreStatLabel(name), value, 0.8, 0.8, 0.8, 0.8, 0.8, 0.8)
        end
        -- Hit past the cap counts less, so its points are below amount x weight.
        local pastCap = ns.HitPastCap(score.hit)
        if pastCap then
            GameTooltip:AddLine("  " .. string.format(L["%s%% hit past the cap counts %d%% of its weight"],
                ns.FormatNumber(pastCap), math.floor(ns.HitPastCapShare(score.hit) * 100 + 0.5)), 0.5, 0.5, 0.5)
        end
        if details and result.scale and result.scale ~= 1 then
            GameTooltip:AddLine("  " .. string.format(L["Weights x %s to compare with other specs"],
                string.format("%g", result.scale)), 0.5, 0.5, 0.5)
        end
    else
        GameTooltip:AddLine(L["No spec detected: spend talent points."], 1, 0.5, 0)
    end

    if ns.db.showGearRank then
        local rank = result.rank
        ns.AddGearRankLines(GameTooltip, {
            class = result.spec and result.spec.class, tree = result.spec and result.spec.tree,
            stars = rank and rank.stars, rank = rank,
        }, true, details, 1, 1, 1)
    end

    if ns.db.showGearScore then
        GameTooltip:AddDoubleLine(L["GearScore (item level)"], result.gearScore, 1, 1, 1, 1, 0.82, 0)
    end
    if details then
        GameTooltip:AddLine(L["/realscore score for the full breakdown"], 0.5, 0.5, 0.5)
    else
        GameTooltip:AddLine(string.format(L["Hold %s for details"], ns.ModifierLabel(ns.DetailsModifier())),
            0.5, 0.5, 0.5)
    end
    GameTooltip:Show()
end

local function Update()
    if not frame then return end
    local result = ns.playerResult
    if not ns.db.showCharacterScore or not result then
        frame:Hide()
        return
    end

    local lines = {}
    local realScore = result.score and result.score.total or "-"
    lines[#lines + 1] = "RealScore |cffffffff" .. realScore .. "|r"
    if ns.db.showGearRank and result.rank then
        lines[#lines + 1] = L["Milestones"] .. " " .. ns.StarsText(result.rank.stars, result.rank.max)
    end
    if ns.db.showGearScore then
        lines[#lines + 1] = "GearScore |cffffffff" .. result.gearScore .. "|r"
    end
    frame.text:SetText(table.concat(lines, "\n"))
    frame:SetSize(frame.text:GetStringWidth() + 4, frame.text:GetStringHeight() + 4)
    frame:Show()
end

local function Create()
    if frame or not PaperDollFrame then return end
    -- Classic-style clients call the model CharacterModelFrame, newer ones CharacterModelScene.
    local anchor = CharacterModelScene or CharacterModelFrame or PaperDollFrame

    frame = CreateFrame("Frame", nil, PaperDollFrame)
    frame:SetPoint("BOTTOMLEFT", anchor, "BOTTOMLEFT", 8, 8)
    frame:SetFrameLevel(anchor:GetFrameLevel() + 10)
    frame.text = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    frame.text:SetPoint("BOTTOMLEFT", 2, 2)
    frame.text:SetJustifyH("LEFT")

    frame:EnableMouse(true)
    frame:SetScript("OnEnter", ShowBreakdown)
    frame:SetScript("OnLeave", function() GameTooltip:Hide() end)

    PaperDollFrame:HookScript("OnShow", Update)
    Update()
end

ns:On("LOGIN", Create)
ns:On("PLAYER_SCORE_UPDATED", Update)
ns:On("SETTINGS_CHANGED", Update)
-- Pressing or releasing the details key while the breakdown is up: rebuild it.
ns:On("DETAILS_KEY_CHANGED", function()
    if frame and GameTooltip:IsShown() and GameTooltip:GetOwner() == frame then ShowBreakdown(frame) end
end)
