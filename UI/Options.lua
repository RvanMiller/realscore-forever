-- RealScore: settings page under Options > AddOns > RealScore (also opened
-- with /realscore options). Checkboxes for each display setting, plus the
-- stat weights for your current spec.
local _, ns = ...
local L = ns.L

local CHECKBOXES = {
    { key = "showCharacterScore", label = "Show scores on the character sheet" },
    { key = "showUnitTooltip", label = "Show scores in player tooltips" },
    { key = "tooltipInspect", label = "Inspect players on mouseover to get their scores", indent = true },
    { key = "showItemTooltip", label = "Show item scores and upgrades in item tooltips" },
    { key = "showGearRank", label = "Show Gear Rank (stars for gear milestones such as hit cap)" },
    { key = "showGearScore", label = "Also show the traditional GearScore (item level based)" },
    { key = "shareScores", label = "Share scores with other RealScore users (group and guild)" },
    { key = "debug", label = "Show debug messages in chat" },
}

local panel = CreateFrame("Frame")
panel.name = "RealScore"
local category
local checkboxes = {}

local title = panel:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
title:SetPoint("TOPLEFT", 16, -16)
title:SetText("RealScore")

local subtitle = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
subtitle:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -8)
subtitle:SetJustifyH("LEFT")

local previous = subtitle
for _, option in ipairs(CHECKBOXES) do
    local checkbox = CreateFrame("CheckButton", nil, panel, "UICheckButtonTemplate")
    checkbox:SetSize(26, 26)
    checkbox:SetPoint("TOPLEFT", previous, "BOTTOMLEFT", (option.indent and 20 or 0) - (previous.indent and 20 or 0),
        previous == subtitle and -16 or -4)
    checkbox.indent = option.indent
    local label = checkbox:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    label:SetPoint("LEFT", checkbox, "RIGHT", 4, 1)
    label:SetText(L[option.label])
    checkbox:SetScript("OnClick", function(self)
        ns.db[option.key] = self:GetChecked() and true or false
        ns:Fire("SETTINGS_CHANGED")
    end)
    checkboxes[option.key] = checkbox
    previous = checkbox
end

-- Stat weights section
local weightsHeader = panel:CreateFontString(nil, "ARTWORK", "GameFontNormal")
weightsHeader:SetPoint("TOPLEFT", previous, "BOTTOMLEFT", 0, -20)
weightsHeader:SetText(L["Stat weights"])

local weightsText = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
weightsText:SetPoint("TOPLEFT", weightsHeader, "BOTTOMLEFT", 0, -8)
weightsText:SetJustifyH("LEFT")
weightsText:SetWidth(560)

local resetButton = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
resetButton:SetSize(260, 24)
resetButton:SetPoint("TOPLEFT", weightsText, "BOTTOMLEFT", 0, -10)
resetButton:SetText(L["Reset my weights for this spec"])

local function CurrentSpec()
    local result = ns.playerResult
    return result and result.spec
end

local function Refresh()
    if not ns.db then return end
    subtitle:SetText(L["Rates gear by the stats that matter for your spec, not by item level."]
        .. "  |cff999999" .. (ns.version or "") .. "|r")
    for key, checkbox in pairs(checkboxes) do
        checkbox:SetChecked(ns.db[key] and true or false)
    end

    local spec = CurrentSpec()
    local lines = {}
    if spec and spec.tree then
        local overrides = ns.GetWeightOverrides(spec.class, spec.tree)
        local count = 0
        for _ in pairs(overrides or {}) do count = count + 1 end
        lines[#lines + 1] = L["Your spec"] .. ": " .. (spec.name or "?")
            .. "  |cff999999(" .. count .. " " .. L["of your own weights"] .. ")|r"
        resetButton:SetEnabled(count > 0)
    else
        lines[#lines + 1] = L["No spec detected: spend talent points."]
        resetButton:SetEnabled(false)
    end
    lines[#lines + 1] = L["See the weights with /realscore weights, change one with /realscore weight <stat> <value>."]
    weightsText:SetText(table.concat(lines, "\n"))
end

resetButton:SetScript("OnClick", function()
    local spec = CurrentSpec()
    local overrides = spec and spec.tree and ns.GetWeightOverrides(spec.class, spec.tree)
    if overrides then
        wipe(overrides)
        ns.WeightsChanged()
    end
    Refresh()
end)

panel:SetScript("OnShow", Refresh)
ns:On("SETTINGS_CHANGED", function() if panel:IsShown() then Refresh() end end)
ns:On("PLAYER_SCORE_UPDATED", function() if panel:IsShown() then Refresh() end end)

ns:On("LOGIN", function()
    Refresh()
    if Settings and Settings.RegisterCanvasLayoutCategory and Settings.RegisterAddOnCategory then
        category = Settings.RegisterCanvasLayoutCategory(panel, "RealScore")
        category.ID = "RealScore"
        Settings.RegisterAddOnCategory(category)
    elseif InterfaceOptions_AddCategory then
        InterfaceOptions_AddCategory(panel)
    end
end)

-- Opens the settings page.
function ns.OpenOptions()
    if category and Settings and Settings.OpenToCategory then
        local id = category.GetID and category:GetID() or category.ID
        if pcall(Settings.OpenToCategory, id) then return end
    end
    if InterfaceOptionsFrame_OpenToCategory then
        InterfaceOptionsFrame_OpenToCategory(panel)
        InterfaceOptionsFrame_OpenToCategory(panel) -- the first call can land on the wrong page
    end
end
