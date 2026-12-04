-- RealScore: localization of text shown in the game's UI (tooltips,
-- character sheet, settings panel). Chat command output stays English.
--
-- Usage: ns.L["English text"]. Each string's key is its English text, so a
-- missing translation simply shows English. Stat names and talent tree names
-- come from the game itself where possible, so they are already translated.
--
-- To add a language, add a block like:
--   if locale == "deDE" then
--       L["Scores in player tooltips"] = "Wertungen in Spieler-Tooltips"
--   end
local _, ns = ...

local L = setmetatable({}, {
    __index = function(_, key) return key end,
})
ns.L = L

local locale = GetLocale and GetLocale() or "enUS"

-- Translations go here, one block per locale (see above).
if locale == "enUS" or locale == "enGB" then
    return
end
