-- RealScore: the windows for sharing debug data (Systems/Telemetry.lua):
--   * the consent dialog, shown once a few seconds after the first login
--   * the export window (/realscore export): the export string to copy, and
--     "I sent this", the only thing that removes the shared data from the logs
--   * a reminder in chat, with a link that opens the export window: on entering
--     an inn or city with consent given, enough to share, and at most once a day
-- Both windows are RealScore's own frames, not the game's StaticPopup dialogs,
-- which can carry addon taint into the game's own UI.
local _, ns = ...
local L = ns.L

local REMIND_MIN_SNAPSHOTS = 25 -- inspected players' snapshots before a reminder
local REMIND_EVERY = 24 * 3600  -- seconds between reminders
local LINK_TYPE = "realscore"

local function CreateWindow(name, width, height)
    local frame = CreateFrame("Frame", name, UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
    frame:SetSize(width, height)
    frame:SetPoint("CENTER", 0, 80)
    frame:SetFrameStrata("DIALOG")
    frame:SetClampedToScreen(true)
    frame:SetMovable(true)
    frame:EnableMouse(true)
    frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", frame.StartMoving)
    frame:SetScript("OnDragStop", frame.StopMovingOrSizing)
    if frame.SetBackdrop then
        frame:SetBackdrop({
            bgFile = "Interface\\Buttons\\WHITE8X8",
            edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
            edgeSize = 14,
            insets = { left = 3, right = 3, top = 3, bottom = 3 },
        })
        frame:SetBackdropColor(0.05, 0.05, 0.05, 0.95)
        frame:SetBackdropBorderColor(0.6, 0.6, 0.6, 1)
    end
    frame.title = frame:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
    frame.title:SetPoint("TOP", 0, -14)
    frame:Hide()
    return frame
end

local function CreateButton(parent, width, text)
    local button = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    button:SetSize(width, 22)
    button:SetText(text)
    return button
end

local function ShowButtonTooltip(button, text)
    button:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText(text, nil, nil, nil, nil, true)
        GameTooltip:Show()
    end)
    button:SetScript("OnLeave", function() GameTooltip:Hide() end)
end

-- ------------------------------------------------------------
-- Consent dialog
-- ------------------------------------------------------------

local consentFrame

local function ShowConsent()
    if not consentFrame then
        consentFrame = CreateWindow("RealScoreConsentFrame", 440, 200)
        consentFrame.title:SetText(L["Help improve RealScore?"])
        local text = consentFrame:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
        text:SetPoint("TOP", consentFrame.title, "BOTTOM", 0, -12)
        text:SetWidth(400)
        text:SetJustifyH("LEFT")
        text:SetText(L["RealScore can collect debug data to help tune its weights and milestones: the gear, talents and scores of players you inspect, and item stats and enchants it can't read yet."]
            .. "\n\n" .. L["It stays on your computer. Nothing is sent unless you export it yourself, and exports never include player names, guilds or GUIDs."]
            .. "\n\n" .. L["You can change this any time in the settings or with /realscore telemetry."])
        consentFrame:SetHeight(text:GetStringHeight() + 100)

        local yes = CreateButton(consentFrame, 120, YES or "Yes")
        yes:SetPoint("BOTTOMRIGHT", consentFrame, "BOTTOM", -6, 14)
        yes:SetScript("OnClick", function()
            consentFrame:Hide()
            ns.SetTelemetryConsent(true)
            ns:Print("Thanks for helping! Debug data is now collected on this computer."
                .. " Share it any time with /realscore export.")
            if not ns.db.tooltipInspect then
                print("  Mouseover inspects are off, so only /realscore score target adds players:"
                    .. " /realscore toggle inspect")
            end
        end)
        local no = CreateButton(consentFrame, 120, NO or "No")
        no:SetPoint("BOTTOMLEFT", consentFrame, "BOTTOM", 6, 14)
        no:SetScript("OnClick", function()
            consentFrame:Hide()
            ns.SetTelemetryConsent(false)
            ns:Print("No debug data is collected. If you change your mind: /realscore telemetry on")
        end)
    end
    consentFrame:Show()
end

-- ------------------------------------------------------------
-- Export window
-- ------------------------------------------------------------

local exportFrame
local exportJob     -- coroutine filling the window, if it is still working
local pendingShared -- what the shown export string holds, until "I sent this"

local function BuildExportFrame()
    local frame = CreateWindow("RealScoreExportFrame", 500, 230)
    frame.title:SetText(L["Share RealScore debug data"])
    tinsert(UISpecialFrames, "RealScoreExportFrame") -- Escape closes it

    -- Read-only edit boxes: a user's edit puts the text back. Single-line on
    -- purpose: a multi-line box stalls on a very long string, while Ctrl+A
    -- and Ctrl+C still copy all of a single-line one.
    local function ReadOnlyBox()
        local box = CreateFrame("EditBox", nil, frame, "InputBoxTemplate")
        box:SetSize(440, 20)
        box:SetAutoFocus(false)
        box:SetFontObject("ChatFontNormal")
        box:SetMaxLetters(0)
        box:SetScript("OnEscapePressed", function() frame:Hide() end)
        box:SetScript("OnTextChanged", function(self, userInput)
            if userInput then
                self:SetText(self.fixedText or "")
                self:HighlightText()
            end
        end)
        box:SetScript("OnEditFocusGained", function(self) self:HighlightText() end)
        box:SetScript("OnMouseUp", function(self) self:HighlightText() end)
        return box
    end

    frame.urlBox = ReadOnlyBox()
    frame.urlBox:SetPoint("TOP", frame.title, "BOTTOM", 0, -12)

    frame.hint = frame:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    frame.hint:SetWidth(460)
    frame.hint:SetJustifyH("CENTER")

    frame.box = ReadOnlyBox()
    frame.box:SetPoint("TOP", frame.hint, "BOTTOM", 0, -10)

    frame.stats = frame:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    frame.stats:SetPoint("TOP", frame.box, "BOTTOM", 0, -10)
    frame.stats:SetWidth(460)

    frame.message = frame:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    frame.message:SetPoint("CENTER", 0, 6)
    frame.message:SetWidth(440)

    local close = CreateButton(frame, 100, CLOSE or "Close")
    close:SetPoint("BOTTOMRIGHT", -14, 12)
    close:SetScript("OnClick", function() frame:Hide() end)
    ShowButtonTooltip(close, L["Closes the window and keeps the data, so you can share it later."])

    frame.sent = CreateButton(frame, 150, L["I sent this"])
    frame.sent:SetPoint("BOTTOM", 0, 12)
    frame.sent:SetScript("OnClick", function()
        if pendingShared then
            ns.ConfirmExportSent(pendingShared)
            pendingShared = nil
            ns:Print("Thanks! What you sent was removed from the logs; the next export only has new data.")
        end
        frame:Hide()
    end)
    ShowButtonTooltip(frame.sent, L["Click this only after you have sent the text. It removes what you sent from the logs, so the next export only has new data."])

    frame:SetScript("OnHide", function()
        exportJob = nil
        GameTooltip:Hide()
    end)
    return frame
end

-- Shows a message in place of the export string.
local function ShowMessage(frame, text)
    pendingShared = nil
    frame.urlBox:Hide()
    frame.hint:Hide()
    frame.box:Hide()
    frame.stats:Hide()
    frame.sent:Hide()
    frame.message:SetText(text)
    frame.message:Show()
end

local function ShowExportString(frame, text, stats)
    local url = ns.REPORT_URL
    frame.hint:ClearAllPoints()
    if url ~= "" then
        frame.urlBox.fixedText = url
        frame.urlBox:SetText(url)
        frame.urlBox:SetCursorPosition(0)
        frame.urlBox:Show()
        frame.hint:SetPoint("TOP", frame.urlBox, "BOTTOM", 0, -10)
        frame.hint:SetText(L["Copy the text below (Ctrl+C) and paste it at the address above, then click \"I sent this\"."]
            .. " " .. L["Player names, guilds and GUIDs are never included."])
    else
        frame.urlBox:Hide()
        frame.hint:SetPoint("TOP", frame.title, "BOTTOM", 0, -12)
        frame.hint:SetText(L["Copy the text below (Ctrl+C) and send it to the RealScore author, then click \"I sent this\"."]
            .. " " .. L["Player names, guilds and GUIDs are never included."])
    end
    frame.hint:Show()

    frame.box.fixedText = text
    frame.box:SetText(text)
    frame.box:Show()
    frame.box:SetFocus()
    frame.box:HighlightText()

    frame.stats:SetText(string.format(L["%d snapshots of %d players, %d items, %d unreadable stats and enchants (%d KB)"],
        stats.snapshots, stats.players, stats.items, stats.unknowns, math.ceil(#text / 1024)))
    frame.stats:Show()
    frame.message:Hide()
    frame.sent:Show()
end

-- Fills the window; runs as a coroutine, a step per frame (see StepJob), so a
-- large log doesn't freeze the game while it is encoded.
local function RunExportJob(frame)
    local payload, shared, stats = ns.BuildExport()
    if stats.snapshots + stats.unknowns == 0 then
        return ShowMessage(frame, L["Nothing to share yet. Inspected players and items RealScore can't read are collected as you play."])
    end
    coroutine.yield()
    local text, err = ns.EncodeExport(payload, coroutine.yield)
    if not text then
        if err == "codec" then
            return ShowMessage(frame, L["This game client can't compress the data. Instead, /reload and send the file WTF\\Account\\<account>\\SavedVariables\\RealScore.lua to the RealScore author."])
        end
        return ShowMessage(frame, L["The export failed:"] .. " " .. tostring(err))
    end
    ShowExportString(frame, text, stats)
    pendingShared = shared
end

local function StepJob(job)
    if job ~= exportJob then return end -- replaced, or the window was closed
    local ok, err = coroutine.resume(job)
    if not ok then
        exportJob = nil
        ns:Debug("Export error: " .. tostring(err))
        ShowMessage(exportFrame, L["The export failed:"] .. " " .. tostring(err))
    elseif coroutine.status(job) == "dead" then
        exportJob = nil
    else
        C_Timer.After(0, function() StepJob(job) end)
    end
end

-- Opens the export window and builds the export string over the next frames.
function ns.ShowExportWindow()
    exportFrame = exportFrame or BuildExportFrame()
    ShowMessage(exportFrame, L["Preparing the export..."])
    exportFrame:Show()
    ns.db.telemetryReminded = time()
    local frame = exportFrame
    local job = coroutine.create(function() RunExportJob(frame) end)
    exportJob = job
    StepJob(job)
end

-- ------------------------------------------------------------
-- Reminder, and the chat link that opens the export window
-- ------------------------------------------------------------

local function MaybeRemind()
    if not (ns.db and ns.db.telemetryConsent) then return end
    if not ns.IsTrue(ns.Call(IsResting)) then return end
    if time() - (ns.db.telemetryReminded or 0) < REMIND_EVERY then return end
    local snapshots = ns.TelemetryCounts()
    if snapshots < REMIND_MIN_SNAPSHOTS then return end
    ns.db.telemetryReminded = time()
    ns:Print(snapshots .. " inspected players are ready to share. Thanks for helping tune RealScore! "
        .. "|cff33ff99|H" .. LINK_TYPE .. ":export|h[Share debug data]|h|r (or /realscore export)")
end

function ns:PLAYER_UPDATE_RESTING()
    MaybeRemind()
end

local function HandleLink(link)
    if type(link) ~= "string" or ns.IsSecret(link) or not link:match("^" .. LINK_TYPE .. ":export") then
        return false
    end
    ns.ShowExportWindow()
    return true
end

if type(LinkUtil) == "table" and type(LinkUtil.RegisterLinkHandler) == "function"
    and not (type(LinkUtil.IsLinkHandlerRegistered) == "function" and LinkUtil.IsLinkHandlerRegistered(LINK_TYPE)) then
    LinkUtil.RegisterLinkHandler(LINK_TYPE, function(link) HandleLink(link) end)
elseif type(hooksecurefunc) == "function" then
    hooksecurefunc("SetItemRef", function(link)
        if HandleLink(link) and ItemRefTooltip then ItemRefTooltip:Hide() end
    end)
end

ns:On("LOGIN", function()
    ns:RegisterEventIfValid("PLAYER_UPDATE_RESTING")
    C_Timer.After(5, function()
        if ns.db.telemetryConsent == nil then
            ShowConsent()
        else
            MaybeRemind()
        end
    end)
end)
