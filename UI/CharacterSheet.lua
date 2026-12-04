-- RealScore: shows the player's RealScore, Gear Rank and Gear Score on the
-- character sheet (bottom-left of the character model). Hovering shows the
-- breakdown and the Gear Rank milestones.
local _, ns = ...
local L = ns.L

local BREAKDOWN_LINES = 6 -- stats listed in the hover breakdown

local frame

local function SpecName(spec)
    if not spec or not spec.tree then return nil end
    return (spec.name or (L["Tree"] .. " " .. spec.tree))
end

local function ShowBreakdown(owner)
    local result = ns.playerResult
    if not result then return end
    GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
    GameTooltip:AddLine("RealScore")

    local score = result.score
    if score then
        GameTooltip:AddDoubleLine(SpecName(result.spec) or "", score.total, 1, 1, 1, 1, 0.82, 0)
        local names = {}
        for name in pairs(score.points) do names[#names + 1] = name end
        table.sort(names, function(a, b) return score.points[a] > score.points[b] end)
        for i = 1, math.min(#names, BREAKDOWN_LINES) do
            local name = names[i]
            GameTooltip:AddDoubleLine("  " .. ns.ScoreStatLabel(name),
                math.floor(score.points[name] + 0.5), 0.8, 0.8, 0.8, 0.8, 0.8, 0.8)
        end
    else
        GameTooltip:AddLine(L["No spec detected: spend talent points."], 1, 0.5, 0)
    end

    local rank = result.rank
    if ns.db.showGearRank and rank then
        GameTooltip:AddDoubleLine(L["Gear Rank"], ns.StarsText(rank.stars), 1, 1, 1)
        for _, entry in ipairs(rank.milestones) do
            local shade = entry.done and { 0.1, 1, 0.1 } or { 0.6, 0.6, 0.6 }
            GameTooltip:AddDoubleLine("  " .. ns.MilestoneLabel(entry.milestone), ns.MilestoneProgress(entry),
                shade[1], shade[2], shade[3], shade[1], shade[2], shade[3])
        end
    end

    if ns.db.showGearScore then
        GameTooltip:AddDoubleLine(L["GearScore (item level)"], result.gearScore, 1, 1, 1, 1, 0.82, 0)
    end
    GameTooltip:AddLine(L["/realscore score for the full breakdown"], 0.5, 0.5, 0.5)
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
        lines[#lines + 1] = L["Gear Rank"] .. " " .. ns.StarsText(result.rank.stars)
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
