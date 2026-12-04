-- RealScore: core bootstrap (namespace, saved variables, events, slash commands)
local ADDON_NAME, ns = ...

local GetMetadata = (C_AddOns and C_AddOns.GetAddOnMetadata) or GetAddOnMetadata
ns.version = GetMetadata(ADDON_NAME, "Version") or "dev"

local defaults = {
    showGearScore = true, -- also show the traditional ilvl-based Gear Score
    debug = false,
}

function ns:Print(...)
    print("|cff33ff99RealScore|r:", ...)
end

function ns:Debug(...)
    if self.db and self.db.debug then
        self:Print("|cff999999[debug]|r", ...)
    end
end

-- Event dispatch: any ns:EVENT_NAME(...) method handles that event.
local frame = CreateFrame("Frame")
ns.eventFrame = frame
frame:SetScript("OnEvent", function(_, event, ...)
    local handler = ns[event]
    if handler then handler(ns, ...) end
end)
frame:RegisterEvent("ADDON_LOADED")
frame:RegisterEvent("PLAYER_LOGIN")

function ns:ADDON_LOADED(name)
    if name ~= ADDON_NAME then return end
    RealScoreDB = RealScoreDB or {}
    for key, value in pairs(defaults) do
        if RealScoreDB[key] == nil then RealScoreDB[key] = value end
    end
    self.db = RealScoreDB
    frame:UnregisterEvent("ADDON_LOADED")
end

function ns:PLAYER_LOGIN()
    self:Debug("v" .. self.version .. " loaded. Type /realscore for options.")
end

-- Slash commands
local commands = {
    gs = function()
        ns.db.showGearScore = not ns.db.showGearScore
        ns:Print("Traditional Gear Score " .. (ns.db.showGearScore and "shown" or "hidden") .. ".")
    end,
    debug = function()
        ns.db.debug = not ns.db.debug
        ns:Print("Debug " .. (ns.db.debug and "on" or "off") .. ".")
    end,
    version = function()
        ns:Print("Version " .. ns.version)
    end,
}

local function PrintHelp()
    ns:Print("Commands:")
    print("  /realscore gs - toggle the traditional Gear Score")
    print("  /realscore debug - toggle debug output")
    print("  /realscore version - show the addon version")
end

SLASH_REALSCORE1 = "/realscore"
SLASH_REALSCORE2 = "/rscore"
SlashCmdList.REALSCORE = function(msg)
    local cmd = strlower(strtrim(msg or ""))
    local fn = commands[cmd]
    if fn then fn() else PrintHelp() end
end
