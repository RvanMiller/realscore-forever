-- RealScore: settings page under Options > AddOns > RealScore (also opened
-- with /realscore options). Checkboxes for each display setting, the key
-- held for tooltip details, and the stat weights for your current spec.
local _, ns = ...
local L = ns.L

local CHECKBOXES = {
    { key = "showCharacterScore", label = "Show scores on the character sheet" },
    { key = "showUnitTooltip", label = "Show scores in player tooltips" },
    { key = "tooltipInspect", label = "Inspect players on mouseover to get their scores", indent = true },
    { key = "showItemTooltip", label = "Show item scores and upgrades in item tooltips" },
    { key = "showGearRank", label = "Show Milestones (a star for each gear milestone reached, such as the hit cap)" },
    { key = "showGearScore", label = "Also show the traditional GearScore (item level based)" },
    { key = "shareScores", label = "Share scores with other RealScore users (group and guild)" },
    { key = "attuneSurvey", label = "Ask other players' Attune addon for their raid attunements" },
    { key = "debug", label = "Show debug messages in chat" },
    { key = "debugShare", label = "Show score sharing messages in chat (sent and received)" },
    -- Consent to collect debug data (Systems/Telemetry.lua), with a button to share it.
    { key = "telemetryConsent", label = "Collect anonymized debug data to help tune RealScore",
      set = function(on) ns.SetTelemetryConsent(on) end, exportButton = true },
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
        if option.set then
            option.set(self:GetChecked() and true or false) -- fires SETTINGS_CHANGED
            return
        end
        ns.db[option.key] = self:GetChecked() and true or false
        ns:Fire("SETTINGS_CHANGED")
    end)
    if option.exportButton then
        local button = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
        button:SetSize(110, 22)
        button:SetPoint("LEFT", label, "RIGHT", 12, 0)
        button:SetText(L["Share data..."])
        button:SetScript("OnClick", function() ns.ShowExportWindow() end)
    end
    checkboxes[option.key] = checkbox
    previous = checkbox
end

-- Details key section: a dropdown of ns.DETAILS_MODIFIERS. It is RealScore's
-- own: the game's menus (MenuUtil, UIDropDownMenu) opened by an addon can
-- taint the game's own unit menus, which then fail on secret values.
local detailsHeader = panel:CreateFontString(nil, "ARTWORK", "GameFontNormal")
detailsHeader:SetPoint("TOPLEFT", previous, "BOTTOMLEFT", 0, -20)
detailsHeader:SetText(L["Tooltip details"])

local detailsText = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
detailsText:SetPoint("TOPLEFT", detailsHeader, "BOTTOMLEFT", 0, -8)
detailsText:SetJustifyH("LEFT")
detailsText:SetWidth(560)
detailsText:SetText(L["Hold this key over a player or your character sheet scores to see each milestone (hit cap, ...) and exactly how its amount adds up."])

local modifierButton = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
modifierButton:SetSize(120, 22)
modifierButton:SetPoint("TOPLEFT", detailsText, "BOTTOMLEFT", 0, -8)
local arrow = modifierButton:CreateTexture(nil, "OVERLAY")
arrow:SetTexture("Interface\\ChatFrame\\UI-ChatIcon-ScrollDown-Up")
arrow:SetSize(16, 16)
arrow:SetPoint("RIGHT", -4, 0)

local ITEM_HEIGHT = 20
local modifierList = CreateFrame("Frame", nil, modifierButton, BackdropTemplateMixin and "BackdropTemplate" or nil)
modifierList:SetPoint("TOPLEFT", modifierButton, "BOTTOMLEFT", 0, -2)
modifierList:SetSize(120, #ns.DETAILS_MODIFIERS * ITEM_HEIGHT + 10)
modifierList:SetFrameStrata("FULLSCREEN_DIALOG")
modifierList:SetClampedToScreen(true)
modifierList:EnableMouse(true)
if modifierList.SetBackdrop then
    modifierList:SetBackdrop({
        bgFile = "Interface\\Buttons\\WHITE8X8",
        edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
        edgeSize = 12,
        insets = { left = 3, right = 3, top = 3, bottom = 3 },
    })
    modifierList:SetBackdropColor(0.04, 0.04, 0.04, 0.95)
    modifierList:SetBackdropBorderColor(0.6, 0.6, 0.6, 1)
end
modifierList:Hide()

local modifierItems = {}
for i, key in ipairs(ns.DETAILS_MODIFIERS) do
    local item = CreateFrame("Button", nil, modifierList)
    item:SetPoint("TOPLEFT", 5, -5 - (i - 1) * ITEM_HEIGHT)
    item:SetPoint("RIGHT", -5, 0)
    item:SetHeight(ITEM_HEIGHT)
    item:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
    item.check = item:CreateTexture(nil, "ARTWORK")
    item.check:SetTexture("Interface\\Buttons\\UI-CheckBox-Check")
    item.check:SetSize(16, 16)
    item.check:SetPoint("LEFT", 2, 0)
    item.text = item:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    item.text:SetPoint("LEFT", item.check, "RIGHT", 4, 0)
    item.key = key
    item:SetScript("OnClick", function()
        modifierList:Hide()
        ns.db.detailsModifier = key
        ns:Fire("SETTINGS_CHANGED")
    end)
    modifierItems[i] = item
end

-- Close on a click anywhere else (the button's own click toggles it).
modifierList:SetScript("OnUpdate", function(self)
    if (IsMouseButtonDown("LeftButton") or IsMouseButtonDown("RightButton"))
        and not self:IsMouseOver() and not modifierButton:IsMouseOver() then
        self:Hide()
    end
end)
modifierButton:SetScript("OnClick", function()
    modifierList:SetShown(not modifierList:IsShown())
end)
panel:SetScript("OnHide", function() modifierList:Hide() end)

-- Stat weights section
local weightsHeader = panel:CreateFontString(nil, "ARTWORK", "GameFontNormal")
weightsHeader:SetPoint("TOPLEFT", modifierButton, "BOTTOMLEFT", 0, -20)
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
    local modifier = ns.DetailsModifier()
    modifierButton:SetText(ns.ModifierLabel(modifier))
    for _, item in ipairs(modifierItems) do
        item.text:SetText(ns.ModifierLabel(item.key))
        item.check:SetShown(item.key == modifier)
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
