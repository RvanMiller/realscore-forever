-- RealScore: slash commands (/realscore, /rscore).
local _, ns = ...

local function PrintStatLines(stats, indent)
    for _, key in ipairs(ns.SortedStatKeys(stats)) do
        print(indent .. ns.StatLabel(key) .. ": " .. ns.FormatNumber(stats[key]))
    end
end

-- An item's enchant as RealScore reads it (ns.GetItemEnchant): its ID, its
-- text, and the stats that count, or that the text wasn't understood.
local function PrintEnchant(link, indent)
    local id = ns.ItemEnchantID(link)
    local enchant = ns.GetItemEnchant(link)
    if not enchant then
        if id then print(indent .. "Enchant " .. id .. ": |cffff8000no enchant line in the tooltip data|r") end
        return
    end
    local parts = {}
    for _, key in ipairs(ns.SortedStatKeys(enchant.stats or {})) do
        parts[#parts + 1] = ns.StatLabel(key) .. " " .. ns.FormatNumber(enchant.stats[key])
    end
    print(indent .. "Enchant " .. tostring(id or "?") .. ": \"" .. enchant.text .. "\" -> "
        .. (#parts > 0 and table.concat(parts, ", ") or "|cffff8000not understood, not counted|r"))
end

-- Warns about items whose enchant couldn't be read in time (ns:ScanGear), which
-- were counted without it.
local function PrintUnreadEnchants(scan)
    if (scan.enchantsPending or 0) == 0 then return end
    local links = {}
    for _, item in ipairs(scan.items) do
        if item.enchantUnread then links[#links + 1] = item.link end
    end
    ns:Print("|cffff8000Enchants not loaded yet, counted without them: " .. table.concat(links, " ")
        .. ". Try again.|r")
end

local function PrintSpec()
    local spec = ns:GetPlayerSpec()
    if not spec.trees then
        ns:Print("Spec: |cffff8000talent trees could not be read|r")
        return
    end

    local line
    if spec.tree then
        line = "Spec: " .. (spec.name or "?") .. " (" .. tostring(spec.class) .. " tree " .. spec.tree .. ")"
        local classWeights = ns.Weights[spec.class]
        if not (classWeights and classWeights[spec.tree]) then
            line = line .. " |cffff8000- no weight table for this class/tree|r"
        end
    else
        line = "Spec: none (no talent points spent, or two trees tied)"
    end
    ns:Print(line)

    local parts = {}
    for i, tree in ipairs(spec.trees) do
        parts[#parts + 1] = (tree.name or ("Tree " .. i)) .. " " .. tree.points
    end
    ns:Print("Talents: " .. table.concat(parts, " / "))
end

-- /realscore stats [items]
local function CmdStats(args)
    local showItems = args:lower() == "items"
    ns:ScanGearWhenReady("player", function(result)
        PrintSpec()
        local line = #result.items .. " items scanned"
        if result.pending > 0 then
            line = line .. " |cffff8000(" .. result.pending .. " not loaded yet; try again)|r"
        end
        ns:Print(line)
        PrintUnreadEnchants(result)

        if showItems then
            for _, item in ipairs(result.items) do
                print("  " .. item.label .. ": " .. item.link)
                if next(item.baseStats) then
                    PrintStatLines(item.baseStats, "      ")
                else
                    print("      (no stats)")
                end
                PrintEnchant(item.link, "      ")
            end
            ns:Print("Totals:")
        end
        if next(result.totals) then
            PrintStatLines(result.totals, "  ")
        else
            print("  (no stats found)")
        end
    end)
end

local ScoreStatLabel = ns.ScoreStatLabel

-- A unit's name for display, or the unit token if the name is hidden (secret).
local function UnitLabel(unit)
    if unit == "player" then return "You" end
    local name = ns.Call(UnitName, unit)
    if type(name) == "string" and not ns.IsSecret(name) and name ~= "" then return name end
    return unit
end

local UNIT_WORDS = { target = "target", t = "target", mouseover = "mouseover", focus = "focus" }

-- Reads "[target|mouseover|focus] [1-3] [items]". Returns unit, tree,
-- showItems, or nil if a word isn't understood. "items" only if allowItems.
local function ParseUnitArgs(args, allowItems)
    local unit, tree, showItems = "player", nil, false
    for word in args:lower():gmatch("%S+") do
        local number = tonumber(word)
        if UNIT_WORDS[word] then
            unit = UNIT_WORDS[word]
        elseif allowItems and word == "items" then
            showItems = true
        elseif number and number >= 1 and number <= 3 and number % 1 == 0 then
            tree = number
        else
            return nil
        end
    end
    return unit, tree, showItems
end

local FormatNumber = ns.FormatNumber

-- "base 300 + gear 120 + talents 10; the game says 430" for a milestone entry,
-- or for a check() milestone (Raid attunements) what is missing.
local function PartsText(entry)
    local milestone = entry.milestone
    if entry.unknown then return "can't be seen. " .. (milestone.unknownText or "") end
    if milestone.breakdown then return milestone.breakdown(entry, true) or "" end
    if entry.missing then
        if #entry.missing == 0 then return milestone.doneText end
        return milestone.missingText .. ": " .. table.concat(entry.missing, ", ")
    end
    local parts = entry.parts
    local percent = entry.milestone.suffix == "%" and "%" or ""
    local terms = {}
    if parts.base > 0 then terms[#terms + 1] = "base " .. FormatNumber(parts.base) end
    terms[#terms + 1] = "gear " .. FormatNumber(parts.gear) .. percent
    if parts.talents then terms[#terms + 1] = "talents " .. FormatNumber(parts.talents) .. percent end
    local text = table.concat(terms, " + ")
    if parts.game then
        text = text .. "; the game says " .. FormatNumber(parts.game) .. percent .. " (counts buffs too)"
    end
    return text
end

-- The talents that add to milestone stats, from ns:GetTalentBonuses.
local function PrintTalentBonuses(talents)
    if not talents then
        print("  |cffff8000Talents couldn't be read: amounts are gear only.|r")
        return
    end
    for _, talent in ipairs(talents.talents) do
        local gives = {}
        if talent.HIT then gives[#gives + 1] = FormatNumber(talent.HIT) .. "% hit" end
        if talent.DEF then gives[#gives + 1] = FormatNumber(talent.DEF) .. " defense" end
        print("  |cff999999Talent " .. talent.name .. " (rank " .. talent.rank .. "): "
            .. table.concat(gives, ", ") .. "|r")
    end
    if #talents.talents == 0 then print("  |cff999999No talents found that add hit or defense.|r") end
    if talents.unloaded > 0 then
        print("  |cffff8000" .. talents.unloaded .. " talent descriptions weren't loaded yet; try again.|r")
    end
end

-- The Milestones lines for a ns:GetUnitScore result. detailed: also how each
-- amount is made up and which talents count.
local function PrintRank(who, result, detailed)
    local rank = result.rank
    if not rank then
        if result.spec.tree then
            ns:Print(who .. ": Milestones - none for this spec yet.")
        end
        return
    end
    ns:Print(who .. ": Milestones " .. ns.StarsText(rank.stars, rank.max, 12) .. " " .. rank.stars .. "/" .. rank.max
        .. " (" .. (ns.ROLE_LABELS[rank.role] or rank.role) .. ")")
    local usesTalents = false
    for _, entry in ipairs(rank.milestones) do
        if entry.parts then usesTalents = true end
        local line = "  " .. (entry.done and "|cff00ff00" or "|cff999999") .. entry.milestone.label .. ": "
            .. ns.MilestoneProgress(entry) .. (entry.done and " - reached" or "") .. "|r"
        if entry.target ~= entry.default then
            line = line .. " |cff999999(your target; default " .. FormatNumber(entry.default)
                .. entry.milestone.suffix .. ")|r"
        end
        print(line)
        if detailed then print("      |cff999999" .. PartsText(entry) .. "|r") end
    end
    if detailed and usesTalents then PrintTalentBonuses(result.talents) end
end

local function PrintScoreUsage()
    ns:Print("Usage: /realscore score [target] [1-3] [items]")
    print("  /realscore score - your score")
    print("  /realscore score target - your target's score (inspects them)")
    print("  /realscore score 1 - your gear scored as talent tree 1 (e.g. Elemental)")
    print("  /realscore score target 2 - your target scored as tree 2")
    print("  add 'items' to list each item that was read")
end

-- /realscore score [target|mouseover|focus] [1-3]: a RealScore and what it is made of.
local function CmdScore(args)
    local unit, tree, showItems = ParseUnitArgs(args, true)
    if not unit then return PrintScoreUsage() end

    local who = UnitLabel(unit)
    if unit ~= "player" then ns:Print("Inspecting " .. who .. "...") end

    ns:GetUnitScore(unit, tree, function(result)
        if result.error then
            ns:Print("|cffff8000" .. who .. ": " .. result.error .. "|r")
            return
        end
        local score, spec, scan, weights = result.score, result.spec, result.scan, result.weights
        local showGearScore = ns.db.showGearScore
        local function PrintGearScore()
            if showGearScore then
                ns:Print(who .. ": Gear Score |cffffd100" .. result.gearScore .. "|r (item level based)")
            end
        end

        if scan.pending > 0 then
            ns:Print("|cffff8000" .. scan.pending .. " items not loaded yet; the score may be low. Try again.|r")
        end
        PrintUnreadEnchants(scan)
        if not spec.tree then
            if not spec.trees then
                ns:Print(who .. ": talents could not be read. Add a tree number, e.g. /realscore score "
                    .. (unit ~= "player" and (unit .. " ") or "") .. "1")
            else
                ns:Print(who .. ": no spec (no talent points spent, or two trees tied). Add a tree number to score anyway.")
            end
            return PrintGearScore()
        end
        local specName = (spec.name or ("tree " .. spec.tree)) .. " " .. tostring(spec.class)
        if spec.overridden then specName = specName .. ", chosen tree" end
        if not score then
            ns:Print("No weights for " .. specName .. " (tree " .. spec.tree .. ").")
            return PrintGearScore()
        end

        ns:Print(who .. ": RealScore |cffffd100" .. score.total .. "|r (" .. specName .. ", "
            .. #scan.items .. " items)")
        if score.enchants ~= 0 then
            print("  Items " .. score.base .. " + enchants |cff00ff00" .. score.enchants .. "|r")
        end
        PrintRank(who, result)
        PrintGearScore()
        if showItems then
            for _, item in ipairs(scan.items) do
                local gs = showGearScore and ("  |cff999999GS " .. item.gearScore .. "|r") or ""
                print("  " .. item.label .. ": " .. item.link .. gs)
            end
        end

        -- Weighted stats, largest contribution first: amount x weight = points
        local names = {}
        for name in pairs(score.points) do names[#names + 1] = name end
        table.sort(names, function(a, b) return score.points[a] > score.points[b] end)
        local pastCap = ns.HitPastCap(score.hit)
        for _, name in ipairs(names) do
            local capped = pastCap and score.hit.cap.stats[name] and " |cff999999(hit cap)|r" or ""
            print(string.format("  %s: %s x %s = %d%s", ScoreStatLabel(name),
                ns.FormatNumber(score.amounts[name]), tostring(weights[name]), math.floor(score.points[name] + 0.5),
                capped))
        end
        if pastCap then
            local cap = score.hit.cap
            print("  |cff999999Hit cap " .. ns.FormatNumber(cap.target) .. "%"
                .. (cap.talents > 0 and (" (" .. ns.FormatNumber(cap.talents) .. "% from talents)") or "")
                .. ": " .. ns.FormatNumber(pastCap) .. "% of the gear's hit is past it and counts "
                .. math.floor(ns.HitPastCapShare(score.hit) * 100 + 0.5) .. "% of its weight"
                .. (cap.spellKeep and (" (" .. math.floor(cap.spellKeep * 100 + 0.5) .. "% up to the "
                    .. ns.FormatNumber(cap.spellTarget) .. "% spell hit cap, for spells; "
                    .. math.floor(cap.keep * 100 + 0.5) .. "% past it)") or "") .. "|r")
        end
        local scale = result.scale or 1
        for _, change in ipairs(result.talentWeights or {}) do
            print("  |cff999999" .. change.name .. " (rank " .. change.rank .. ") adds "
                .. string.format("%g", change.add * scale) .. " to the " .. ScoreStatLabel(change.stat) .. " weight|r")
        end
        if scale ~= 1 then
            local _, main = ns.SpecScale(spec)
            print(string.format("  |cff999999Weights are x %g, what %s costs on items, so scores compare across specs|r",
                scale, ScoreStatLabel(main)))
        end

        -- Recognized stats that count 0 for this spec
        local ignored = {}
        for name, amount in pairs(score.amounts) do
            if not score.points[name] then
                ignored[#ignored + 1] = ScoreStatLabel(name) .. " " .. ns.FormatNumber(amount)
            end
        end
        if #ignored > 0 then
            table.sort(ignored)
            print("  |cff999999Not counted for this spec: " .. table.concat(ignored, ", ") .. "|r")
        end

        -- Game stat keys RealScore doesn't recognize (please report these)
        local unknown = {}
        for key in pairs(score.unmapped) do unknown[#unknown + 1] = key end
        if #unknown > 0 then
            table.sort(unknown)
            print("  |cffff8000Unrecognized stats: " .. table.concat(unknown, ", ") .. "|r")
        end
    end)
end

-- /realscore rank [target|mouseover|focus] [1-3]: milestone stars and progress.
local function CmdRank(args)
    local unit, tree = ParseUnitArgs(args, false)
    if not unit then
        ns:Print("Usage: /realscore rank [target] [1-3]")
        return
    end
    local who = UnitLabel(unit)
    if unit ~= "player" then ns:Print("Inspecting " .. who .. "...") end

    ns:GetUnitScore(unit, tree, function(result)
        if result.error then
            ns:Print("|cffff8000" .. who .. ": " .. result.error .. "|r")
            return
        end
        if not result.spec.tree then
            ns:Print(who .. ": no spec (no talent points spent, or two trees tied). Add a tree number, e.g. /realscore rank "
                .. (unit ~= "player" and (unit .. " ") or "") .. "1")
            return
        end
        if result.scan.pending > 0 then
            ns:Print("|cffff8000" .. result.scan.pending .. " items not loaded yet; try again.|r")
        end
        PrintUnreadEnchants(result.scan)
        PrintRank(who, result, true)
    end)
end

-- /realscore diag healer: the Healing readiness model's numbers for your
-- character next to the game's own, to confirm Data/Healing.lua.
local function CmdDiagHealer()
    local _, class = ns.Call(UnitClass, "player")
    local constants = class and ns.HEALER_CLASSES[class]
    if not constants then
        return ns:Print("Healing readiness has no model for your class.")
    end
    local function Number(value)
        value = ns.Num(value)
        return value and FormatNumber(math.floor(value * 10 + 0.5) / 10) or "?"
    end
    ns:ScanGearWhenReady("player", function(scan)
        local learned = ns:GetHealerTalents("player", class)
        local talents = learned and next(learned) and learned or ns.HEALER_TYPICAL_TALENTS[class]
        local gear = ns.HealerGearTotals(scan)
        local healing, d = ns.HealerFightHealing(class, talents, gear)
        ns:Print("Diagnostics (Healing readiness model, " .. class .. "):")
        print("  Gear without enchants: healing " .. gear.HEAL .. ", Intellect " .. gear.INT .. ", Spirit " .. gear.SPI
            .. ", MP5 " .. gear.MP5)
        local names = {}
        for name, rank in pairs(talents) do names[#names + 1] = name .. " " .. rank end
        table.sort(names)
        print("  Talents used: " .. (#names > 0 and table.concat(names, ", ") or "none")
            .. ((learned and next(learned)) and "" or " |cffff8000(not found: the usual ones assumed)|r"))

        -- Mana and Spirit without gear: the game's base stats (UnitStat's first result).
        local baseInt = ns.Call(UnitStat, "player", 4)
        local baseSpirit = ns.Call(UnitStat, "player", 5)
        print("  Base Spirit: model " .. constants.spirit .. ", game " .. Number(baseSpirit)
            .. "; base Intellect (game) " .. Number(baseInt))
        print("  Maximum mana: model " .. Number(d.pool) .. " (" .. constants.mana .. " without gear), game "
            .. Number(ns.Call(UnitPowerMax, "player", 0)) .. " (also counts enchants and buffs)")
        local _, casting = ns.Call(GetManaRegen)
        print("  Regen while casting: model " .. Number(d.regen) .. " MP5, game "
            .. (ns.Num(casting) and Number(casting * 5) or "?") .. " MP5 (GetManaRegen x 5; also counts buffs)")
        print("  Healing power: model " .. Number(d.power) .. ", game " .. Number(ns.Call(GetSpellBonusHealing)))

        -- The spell the model casts, as the game describes that rank.
        local spell = constants.spell
        local cast, cost
        local info = ns.Call(C_Spell and C_Spell.GetSpellInfo, spell.spellID)
        if type(info) == "table" then
            cast = ns.Num(info.castTime)
        else
            cast = ns.Num(select(4, ns.Call(GetSpellInfo, spell.spellID)))
        end
        local costs = ns.Call(C_Spell and C_Spell.GetSpellPowerCost, spell.spellID) or ns.Call(GetSpellPowerCost, spell.spellID)
        if type(costs) == "table" and type(costs[1]) == "table" then cost = ns.Num(costs[1].cost) end
        local text = ns.Call(C_Spell and C_Spell.GetSpellDescription, spell.spellID)
            or ns.Call(GetSpellDescription, spell.spellID)
        if type(text) ~= "string" or ns.IsSecret(text) or text == "" then
            ns.Call(C_Spell and C_Spell.RequestLoadSpellData, spell.spellID)
            text = "not loaded yet, try again"
        end
        print("  Spell: " .. spell.name .. " (spell " .. spell.spellID .. "): model heals " .. spell.heal .. " + "
            .. spell.coefficient .. " x healing power, " .. spell.cost .. " mana, " .. spell.cast .. " s")
        print("      game: " .. (cost and (Number(cost) .. " mana") or "cost ?") .. ", "
            .. (cast and (Number(cast / 1000) .. " s") or "cast ?") .. " (without talents); " .. text)
        print(string.format("  Model: %.1f casts of %d healing in 5 min = %.1fk healing", d.casts, math.floor(d.perCast + 0.5), healing / 1000))
    end)
end

-- /realscore diag: raw hit numbers from the game and every talent that
-- mentions hit or defense, for checking how milestones add them up.
-- /realscore diag healer: the Healing readiness model instead.
local function CmdDiag(args)
    if (args or ""):lower() == "healer" then return CmdDiagHealer() end
    local function Raw(fn, ...)
        if type(fn) ~= "function" then return "missing" end
        local ok, value = pcall(fn, ...)
        if not ok then return "error" end
        if ns.IsSecret(value) then return "secret" end
        return tostring(value)
    end
    ns:Print("Diagnostics (hit and defense):")
    print("  GetHitModifier: " .. Raw(GetHitModifier) .. ", GetSpellHitModifier: " .. Raw(GetSpellHitModifier))
    if GetCombatRatingBonus then
        print("  GetCombatRatingBonus melee/ranged/spell hit: " .. Raw(GetCombatRatingBonus, CR_HIT_MELEE or 6)
            .. " / " .. Raw(GetCombatRatingBonus, CR_HIT_RANGED or 7) .. " / " .. Raw(GetCombatRatingBonus, CR_HIT_SPELL or 8))
    end
    local base, bonus = ns.Call(UnitDefense, "player")
    print("  UnitDefense: " .. tostring(ns.Num(base)) .. " + " .. tostring(ns.Num(bonus)))
    print("  GetTraitDescription: " .. (C_Traits and C_Traits.GetTraitDescription and "exists" or "missing")
        .. ", C_Spell.GetSpellDescription: " .. (C_Spell and C_Spell.GetSpellDescription and "exists" or "missing"))

    ns:ScanGearWhenReady("player", function(scan)
        local totals = ns.GearStatTotals(scan)
        print("  Gear: hit " .. tostring(totals.HIT or 0) .. ", ranged-only hit " .. tostring(totals.RANGED_HIT or 0)
            .. " (tenths of %), defense " .. tostring(totals.DEF or 0))

        local talents = ns:TalentDiagnostics("player")
        if not talents then
            print("  |cffff8000Talents couldn't be read.|r")
            return
        end
        local noText, shown = 0, 0
        for _, d in ipairs(talents) do
            local text = d.traitText or d.spellText
            if not text then
                noText = noText + 1
            else
                local lower = text:lower()
                if lower:find("hit", 1, true) or lower:find("defense", 1, true) or lower:find("resist your", 1, true)
                    or next(d.bonus or {}) then
                    shown = shown + 1
                    local read = {}
                    for stat, value in pairs(d.bonus or {}) do read[#read + 1] = stat .. " " .. tostring(value) end
                    print("  |cffffd100" .. tostring(d.name) .. "|r (rank " .. d.rank .. ", spell "
                        .. tostring(d.spellID) .. ", " .. (d.traitText and "talent text" or "spell text") .. "): " .. text)
                    print("      read as: " .. (#read > 0 and table.concat(read, ", ") or "nothing"))
                end
            end
        end
        print("  " .. #talents .. " talents learned, " .. shown .. " mention hit/defense, "
            .. noText .. " without a description")
    end)
end

-- /realscore item <shift-click an item>: raw GetItemStats keys, for checking
-- which stats the client reports compared with the item's tooltip, and the
-- enchant RealScore reads from the tooltip data.
local function CmdItem(args)
    local itemString = args:match("|H(item:[^|]+)|h") or args:match("^(item:[%d:%-]+)")
    if not itemString then
        ns:Print("Usage: /realscore item <shift-click an item>")
        return
    end
    ns.Retry(function(isLastTry)
        local loaded = ns.EnsureItemLoaded(itemString)
        if not loaded and not isLastTry then return false end
        ns:Print("Stats for " .. args .. (loaded and "" or " |cffff8000(item data not loaded)|r"))
        local stats = ns.GetItemStats(itemString)
        if not next(stats) then
            print("  (no stats returned)")
        end
        for _, key in ipairs(ns.SortedStatKeys(stats)) do
            print("  " .. key .. " = " .. ns.FormatNumber(stats[key]) .. "  |cff999999(" .. ns.StatLabel(key) .. ")|r")
        end
        PrintEnchant(itemString, "  ")
        return true
    end)
end

local function CmdGearScore()
    ns.db.showGearScore = not ns.db.showGearScore
    ns:Print("Traditional Gear Score " .. (ns.db.showGearScore and "shown" or "hidden") .. ".")
    ns:Fire("SETTINGS_CHANGED")
end

-- /realscore toggle <name>: turns a display setting on or off.
local TOGGLES = {
    sheet = { key = "showCharacterScore", label = "Scores on the character sheet" },
    players = { key = "showUnitTooltip", label = "Scores in player tooltips" },
    inspect = { key = "tooltipInspect", label = "Inspecting players on mouseover" },
    items = { key = "showItemTooltip", label = "Scores in item tooltips" },
    share = { key = "shareScores", label = "Sharing scores with other RealScore users" },
    attune = { key = "attuneSurvey", label = "Asking other players' Attune addon for their raid attunements" },
    rank = { key = "showGearRank", label = "Milestone stars" },
}
local TOGGLE_ORDER = { "sheet", "players", "inspect", "items", "share", "attune", "rank" }

local function CmdToggle(args)
    local toggle = TOGGLES[args:lower()]
    if not toggle then
        ns:Print("Usage: /realscore toggle <name>")
        for _, name in ipairs(TOGGLE_ORDER) do
            local t = TOGGLES[name]
            print("  " .. name .. " - " .. t.label .. " (" .. (ns.db[t.key] and "on" or "off") .. ")")
        end
        return
    end
    ns.db[toggle.key] = not ns.db[toggle.key]
    ns:Print(toggle.label .. ": " .. (ns.db[toggle.key] and "on" or "off") .. ".")
    ns:Fire("SETTINGS_CHANGED")
end

-- /realscore debug [share]: general debug output, or the score sharing log.
local function CmdDebug(args)
    if args:lower() == "share" then
        ns.db.debugShare = not ns.db.debugShare
        ns:Print("Score sharing log " .. (ns.db.debugShare and "on" or "off") .. "."
            .. (ns.db.debugShare and not ns.db.shareScores and " Sharing itself is off: /realscore toggle share" or ""))
    else
        ns.db.debug = not ns.db.debug
        ns:Print("Debug " .. (ns.db.debug and "on" or "off") .. ".")
    end
    ns:Fire("SETTINGS_CHANGED")
end

local function Ago(time)
    return string.format("%.0f s ago", GetTime() - time)
end

-- /realscore shared: what score sharing sent and received this session.
local function CmdShared()
    ns:Print("Score sharing is " .. (ns.db.shareScores and "on" or "off")
        .. ", log " .. (ns.db.debugShare and "on" or "off (/realscore debug share)") .. ".")
    local channels = {}
    for channel in pairs(ns.shareSent) do channels[#channels + 1] = channel end
    table.sort(channels)
    if #channels == 0 then print("  Sent: nothing yet") end
    for _, channel in ipairs(channels) do
        local sent = ns.shareSent[channel]
        print("  Sent to " .. channel .. " " .. Ago(sent.time) .. ": " .. sent.message .. " (" .. sent.result .. ")")
    end
    local names = {}
    for name in pairs(ns.sharedScores) do names[#names + 1] = name end
    table.sort(names)
    if #names == 0 then print("  Received: nothing yet") end
    for _, name in ipairs(names) do
        local entry = ns.sharedScores[name]
        print(string.format("  From %s on %s %s: %s %s, RealScore %s, GearScore %d, %s stars, attunements %s",
            name, entry.channel or "?", Ago(entry.time), entry.specName or "no spec", entry.class,
            tostring(entry.realScore or "-"), entry.gearScore, tostring(entry.stars or "-"),
            ns.EncodeAttunements(entry.attunements)))
    end
    -- Raid attunements from other players' Attune addon (Systems/AttuneAddon.lua).
    print("  Attune addon surveys " .. (ns.db.attuneSurvey and "on" or "off (/realscore toggle attune)") .. ":")
    names = {}
    for name in pairs(ns.attuneSurveys) do names[#names + 1] = name end
    for name in pairs(ns.attuneAddonData) do
        if not ns.attuneSurveys[name] then names[#names + 1] = name end
    end
    table.sort(names)
    if #names == 0 then print("    nothing sent or received yet") end
    for _, name in ipairs(names) do
        local data = ns.attuneAddonData[name]
        local sent = ns.attuneSurveys[name]
        print("    " .. name .. ": " .. (sent and ("survey sent " .. Ago(sent)) or "not surveyed")
            .. (data and (", attunements " .. ns.EncodeAttunements(data.attunements) .. " (" .. data.source
                .. ", " .. Ago(data.time) .. ")") or ", no answer"))
    end
end

-- /realscore log [on|off|clear]: the inspect log (Systems/Log.lua).
local function CmdLog(args)
    local word = args:lower()
    if word == "on" or word == "off" then
        ns.SetInspectLog(word == "on")
        ns:Print("Inspect log " .. word .. "."
            .. (word == "on" and not ns.db.tooltipInspect
                and " Mouseover inspects are off, so only /realscore score target is logged: /realscore toggle inspect"
                or ""))
        return
    end
    local stats = ns.InspectLogStats()
    if word == "clear" or word == "clear yes" then
        if not stats then return ns:Print("The inspect log is already empty.") end
        if word == "clear" then
            return ns:Print("This deletes " .. tostring(stats.snapshots or "every") .. " saved snapshots."
                .. " Type /realscore log clear yes to go ahead.")
        end
        ns.ClearInspectLog()
        return ns:Print("Inspect log cleared. It is saved to disk at the next /reload or logout.")
    end
    if word ~= "" then
        ns:Print("Usage: /realscore log [on|off|clear]")
        return
    end

    ns:Print("Inspect log " .. (ns.db.logInspects and "|cff00ff00on|r" or "off")
        .. ": saves the gear, talents and scores of players you inspect, for tuning.")
    if not stats then
        print("  Nothing saved yet.")
    elseif stats.schema then
        print("  |cffff8000The saved log is from another RealScore version (schema " .. tostring(stats.schema)
            .. "). /realscore log clear yes to start over.|r")
    else
        print(string.format("  %d snapshots of %d players (at most %d), %d items", stats.snapshots,
            stats.players, stats.max, stats.items))
        if stats.first then
            print("  From " .. date("%Y-%m-%d %H:%M", stats.first) .. " to " .. date("%Y-%m-%d %H:%M", stats.last))
        end
    end
    print("  The game writes it to WTF\\Account\\<account>\\SavedVariables\\RealScore.lua at /reload or logout.")
    print("  /realscore log on|off - start or stop logging; /realscore log clear - delete it")
end

-- ------------------------------------------------------------
-- Stat weights: /realscore weights [1-3], /realscore weight [1-3] <STAT> <value|reset>
-- Without a tree number they apply to your current spec.
-- ------------------------------------------------------------

-- Reads an optional leading tree number. Returns class, tree, rest of args
-- (or nil and an error message).
local function WeightTarget(args)
    local _, class = UnitClass("player")
    local treeWord, rest = args:match("^([1-3])%s*(.-)$")
    local tree = tonumber(treeWord)
    if not tree then
        tree = ns:GetPlayerSpec().tree
        rest = args
    end
    if not tree then
        return nil, nil, "No spec detected. Add a tree number (1-3) after the command."
    end
    if not (ns.Weights[class] and ns.Weights[class][tree]) then
        return nil, nil, "No weights for " .. tostring(class) .. " tree " .. tree .. "."
    end
    return class, tree, rest
end

local function TreeLabel(class, tree)
    local names = ns.TREE_NAMES[class]
    return (names and names[tree] or ("tree " .. tree)) .. " " .. class
end

local function CmdWeights(args)
    local class, tree, rest = WeightTarget(args)
    if not class then return ns:Print(rest) end
    local defaults = ns.Weights[class][tree]
    local overrides = ns.GetWeightOverrides(class, tree) or {}
    local weights, talentWeights = ns.GetWeights({ class = class, tree = tree },
        ns:GetWeightTalents("player", class))
    local fromTalents = {} -- [stat] = "+0.5 from Mental Dexterity rank 3"
    for _, change in ipairs(talentWeights) do
        local text = "+" .. string.format("%g", change.add) .. " from " .. change.name .. " rank " .. change.rank
        fromTalents[change.stat] = fromTalents[change.stat] and (fromTalents[change.stat] .. ", " .. text) or text
    end

    ns:Print("Stat weights for " .. TreeLabel(class, tree) .. " (|cff00ff00green|r = your own value):")
    local names = {}
    for name, weight in pairs(weights) do
        if weight ~= 0 or overrides[name] then names[#names + 1] = name end
    end
    table.sort(names, function(a, b)
        if weights[a] ~= weights[b] then return weights[a] > weights[b] end
        return a < b
    end)
    for _, name in ipairs(names) do
        local line = "  " .. name .. " - " .. ns.ScoreStatLabel(name) .. ": "
        if overrides[name] then
            line = line .. "|cff00ff00" .. tostring(weights[name]) .. "|r |cff999999(default "
                .. tostring(defaults[name] or 0) .. ")|r"
        else
            line = line .. tostring(weights[name])
        end
        if fromTalents[name] then line = line .. " |cff999999(" .. fromTalents[name] .. ")|r" end
        print(line)
    end
    local scale, main = ns.SpecScale({ class = class, tree = tree })
    if main then
        print(string.format("  Main stat: %s. Scores use these weights x %g (the %s role's scale),"
            .. " so scores compare across specs.", ns.ScoreStatLabel(main), scale, ns.SpecRole({ class = class, tree = tree }) or "?"))
    end
    print("  Change one with /realscore weight <STAT> <value>, e.g. /realscore weight HIT 1.6")
end

local function CmdWeight(args)
    local class, tree, rest = WeightTarget(args)
    if not class then return ns:Print(rest) end
    local stat, value = rest:match("^(%S+)%s*(%S*)$")
    stat = stat and stat:upper()

    if stat == "RESET" then
        local overrides = ns.GetWeightOverrides(class, tree)
        if overrides then wipe(overrides) end
        ns.WeightsChanged()
        return ns:Print("All your weights for " .. TreeLabel(class, tree) .. " are back to the defaults.")
    end
    if not stat or not ns.SCORE_STAT_LABELS[stat] or value == "" then
        ns:Print("Usage: /realscore weight [1-3] <STAT> <value|reset>, or /realscore weight [1-3] reset")
        print("  STAT is a name from /realscore weights, e.g. STR, AGI, SP, HEAL, HIT, CRIT, MH_DPS")
        return
    end

    if value:lower() == "reset" then
        local overrides = ns.GetWeightOverrides(class, tree)
        if overrides then overrides[stat] = nil end
        ns.WeightsChanged()
        return ns:Print(stat .. " for " .. TreeLabel(class, tree) .. " is back to the default ("
            .. tostring(ns.Weights[class][tree][stat] or 0) .. ").")
    end
    local number = tonumber(value)
    if not number or number < 0 or number > 100 then
        return ns:Print("The weight must be a number from 0 to 100.")
    end
    ns.GetWeightOverrides(class, tree, true)[stat] = number
    ns.WeightsChanged()
    ns:Print(stat .. " for " .. TreeLabel(class, tree) .. " set to " .. tostring(number) .. ".")
end

-- ------------------------------------------------------------
-- Milestone targets: /realscore cap [1-3] <name> <value|reset>
-- ------------------------------------------------------------

local MILESTONE_BY_KEY = {}
for _, milestone in ipairs(ns.MILESTONES) do
    if milestone.key then MILESTONE_BY_KEY[milestone.key] = milestone end -- no key: fixed target
end

local function TargetText(milestone, value)
    return ns.FormatNumber(value) .. milestone.suffix
end

local function CmdCap(args)
    local class, tree, rest = WeightTarget(args)
    if not class then return ns:Print(rest) end
    local spec = { class = class, tree = tree }
    local label = TreeLabel(class, tree)
    local name, value = rest:match("^(%S+)%s*(%S*)$")
    name = name and name:lower()

    if name == "reset" then
        local overrides = ns.GetMilestoneOverrides(class, tree)
        if overrides then wipe(overrides) end
        ns.MilestonesChanged()
        return ns:Print("All milestone targets for " .. label .. " are back to the defaults.")
    end

    local milestone = name and MILESTONE_BY_KEY[name]
    if not milestone or value == "" then
        ns:Print("Usage: /realscore cap [1-3] <name> <value|reset>, or /realscore cap [1-3] reset")
        local list = {}
        for _, entry in ipairs((ns.SpecMilestones(spec))) do
            if entry.milestone.key then list[#list + 1] = entry end
        end
        if #list == 0 then
            print("  " .. label .. " has no milestone targets to change.")
        end
        for _, entry in ipairs(list) do
            local line = "  " .. entry.milestone.key .. " - " .. entry.milestone.label .. ": "
            if entry.target ~= entry.default then
                line = line .. "|cff00ff00" .. TargetText(entry.milestone, entry.target) .. "|r |cff999999(default "
                    .. TargetText(entry.milestone, entry.default) .. ")|r"
            else
                line = line .. TargetText(entry.milestone, entry.target)
            end
            print(line)
        end
        print("  Targets are totals like the character sheet's (gear + talents), e.g. /realscore cap hit 8")
        return
    end

    local default = milestone.targets[ns.SpecRole(spec) or ""]
    if not default then
        return ns:Print(milestone.label .. " isn't a milestone for " .. label .. ".")
    end
    if value:lower() == "reset" then
        local overrides = ns.GetMilestoneOverrides(class, tree)
        if overrides then overrides[milestone.id] = nil end
        ns.MilestonesChanged()
        return ns:Print(milestone.label .. " for " .. label .. " is back to the default ("
            .. TargetText(milestone, default) .. ").")
    end
    local number = tonumber(value)
    if not number or number < 0 or number > 1000 then
        return ns:Print("The target must be a number from 0 to 1000.")
    end
    ns.GetMilestoneOverrides(class, tree, true)[milestone.id] = number
    ns.MilestonesChanged()
    ns:Print(milestone.label .. " for " .. label .. " set to " .. TargetText(milestone, number) .. ".")
end

-- /realscore unknowns [on|off|clear]: the unknowns log (Systems/Unknowns.lua).
local function CmdUnknowns(args)
    local word = args:lower()
    if word == "on" or word == "off" then
        ns.SetUnknownsLog(word == "on")
        return ns:Print("Unknowns log " .. word .. "."
            .. (word == "on" and " Your gear, inspected players' gear and items you hover are checked." or ""))
    end
    local log = ns.UnknownsLog()
    if word == "clear" then
        ns.ClearUnknownsLog()
        return ns:Print("Unknowns log cleared. It is saved to disk at the next /reload or logout.")
    end
    if word ~= "" then
        return ns:Print("Usage: /realscore unknowns [on|off|clear]")
    end

    ns:Print("Unknowns log " .. (ns.db.logUnknowns and "|cff00ff00on|r" or "off")
        .. ": saves enchants and stats RealScore can't read, to RealScoreUnknowns.")
    if not log then return print("  Nothing saved yet.") end
    local function Sorted(list)
        local keys = {}
        for key in pairs(list) do keys[#keys + 1] = key end
        table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
        return keys
    end
    local enchants, stats = Sorted(log.enchants), Sorted(log.stats)
    print("  Enchants not understood: " .. #enchants)
    for _, key in ipairs(enchants) do
        local entry = log.enchants[key]
        print("    " .. tostring(entry.enchantID or "?") .. ": \"" .. tostring(entry.text) .. "\" ("
            .. entry.items .. " items, e.g. " .. tostring(entry.name) .. ")")
    end
    print("  Stat keys not recognized: " .. #stats)
    for _, key in ipairs(stats) do
        local entry = log.stats[key]
        print("    " .. key .. " = " .. tostring(entry.value) .. " (" .. entry.items .. " items, e.g. "
            .. tostring(entry.name) .. ")")
    end
    print("  Kinds of \"Equip:\" lines: " .. #Sorted(log.equip) .. " (listed in the saved file only)")
    print("  At most " .. ns.UNKNOWNS_MAX_ENTRIES .. " of each. Saved to disk at /reload or logout.")
end

-- /realscore telemetry [on|off]: consent to collect debug data (Systems/Telemetry.lua).
local function CmdTelemetry(args)
    local word = args:lower()
    if word == "on" or word == "off" then
        ns.SetTelemetryConsent(word == "on")
        if word == "on" then
            return ns:Print("Debug data collection on. Thanks! Share it any time with /realscore export.")
        end
        return ns:Print("Debug data collection off. What was already collected stays until you share it"
            .. " (/realscore export) or delete it (/realscore log clear, /realscore unknowns clear).")
    end
    if word ~= "" then
        return ns:Print("Usage: /realscore telemetry [on|off]")
    end
    local consent = ns.db.telemetryConsent
    ns:Print("Debug data collection: " .. (consent and "|cff00ff00on|r" or consent == false and "off" or "not asked yet")
        .. ". It saves the gear, talents and scores of players you inspect, and item stats and enchants"
        .. " RealScore can't read, on this computer.")
    local snapshots, unknowns = ns.TelemetryCounts()
    print("  Ready to share: " .. snapshots .. " inspected players' snapshots, " .. unknowns
        .. " unreadable stats and enchants.")
    print("  Nothing is sent unless you export it, and exports never include player names, guilds or GUIDs.")
    print("  /realscore export - copy it to share; /realscore telemetry on|off - start or stop collecting")
end

local function CmdExport()
    ns.ShowExportWindow()
end

local function CmdOptions()
    ns.OpenOptions()
end

local function CmdVersion()
    ns:Print("Version " .. ns.version)
end

local commands = {
    score = CmdScore,
    stats = CmdStats,
    item = CmdItem,
    gs = CmdGearScore,
    toggle = CmdToggle,
    weights = CmdWeights,
    weight = CmdWeight,
    rank = CmdRank,
    cap = CmdCap,
    diag = CmdDiag,
    options = CmdOptions,
    debug = CmdDebug,
    shared = CmdShared,
    log = CmdLog,
    unknowns = CmdUnknowns,
    telemetry = CmdTelemetry,
    export = CmdExport,
    version = CmdVersion,
}

local function PrintHelp()
    ns:Print("Commands:")
    print("  /realscore score - your RealScore and how it is calculated")
    print("  /realscore score target - your target's RealScore (inspects them)")
    print("  /realscore score 1-3 - score as a talent tree (e.g. 1 = Elemental)")
    print("  /realscore stats - your spec and summed gear stats")
    print("  /realscore stats items - same, with each item's stats")
    print("  /realscore item <item link> - raw stats the game reports for an item")
    print("  /realscore gs - toggle the traditional Gear Score")
    print("  /realscore toggle - turn displays on/off (sheet, players, inspect, items, share, attune, rank)")
    print("  /realscore weights [1-3] - stat weights for your spec (or a tree)")
    print("  /realscore weight [1-3] <STAT> <value|reset> - set your own weight")
    print("  /realscore rank [target] [1-3] - milestone stars and progress (hit cap, ...)")
    print("  /realscore cap [1-3] <hit|defense> <value|reset> - change a milestone target")
    print("  /realscore diag [healer] - game numbers for checking hit and defense (or the healer model)")
    print("  /realscore options - open the settings page")
    print("  /realscore debug - toggle debug output")
    print("  /realscore debug share - toggle the score sharing log (messages sent and received)")
    print("  /realscore shared - scores sent and received this session")
    print("  /realscore log [on|off|clear] - save inspected players' gear and scores, for tuning")
    print("  /realscore unknowns [on|off|clear] - save enchants and stats RealScore can't read")
    print("  /realscore telemetry [on|off] - collect anonymized debug data (both logs) to help tune RealScore")
    print("  /realscore export - copy the collected debug data to share it")
    print("  /realscore version - show the addon version")
end

SLASH_REALSCORE1 = "/realscore"
SLASH_REALSCORE2 = "/rscore"
SlashCmdList.REALSCORE = function(msg)
    local cmd, args = strtrim(msg or ""):match("^(%S*)%s*(.-)$")
    local fn = commands[cmd:lower()]
    if fn then fn(args) else PrintHelp() end
end
