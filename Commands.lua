-- RealScore: slash commands (/realscore, /rscore).
local _, ns = ...

local function PrintStatLines(stats, indent)
    for _, key in ipairs(ns.SortedStatKeys(stats)) do
        print(indent .. ns.StatLabel(key) .. ": " .. ns.FormatNumber(stats[key]))
    end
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

        if showItems then
            for _, item in ipairs(result.items) do
                print("  " .. item.label .. ": " .. item.link)
                if next(item.stats) then
                    PrintStatLines(item.stats, "      ")
                else
                    print("      (no stats)")
                end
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
    local unit, tree, showItems = "player", nil, false
    for word in args:lower():gmatch("%S+") do
        local number = tonumber(word)
        if UNIT_WORDS[word] then
            unit = UNIT_WORDS[word]
        elseif word == "items" then
            showItems = true
        elseif number and number >= 1 and number <= 3 and number % 1 == 0 then
            tree = number
        else
            return PrintScoreUsage()
        end
    end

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
        for _, name in ipairs(names) do
            print(string.format("  %s: %s x %s = %d", ScoreStatLabel(name),
                ns.FormatNumber(score.amounts[name]), tostring(weights[name]), math.floor(score.points[name] + 0.5)))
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

-- /realscore item <shift-click an item>: raw GetItemStats keys, for checking
-- which stats the client reports compared with the item's tooltip.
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
}
local TOGGLE_ORDER = { "sheet", "players", "inspect", "items", "share" }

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

local function CmdDebug()
    ns.db.debug = not ns.db.debug
    ns:Print("Debug " .. (ns.db.debug and "on" or "off") .. ".")
    ns:Fire("SETTINGS_CHANGED")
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
        return nil, nil, "No spec detected. Add a tree number, e.g. /realscore weights 1"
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
    local weights = ns.GetWeights({ class = class, tree = tree })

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
        print(line)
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
    options = CmdOptions,
    debug = CmdDebug,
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
    print("  /realscore toggle - turn displays on/off (sheet, players, inspect, items, share)")
    print("  /realscore weights [1-3] - stat weights for your spec (or a tree)")
    print("  /realscore weight [1-3] <STAT> <value|reset> - set your own weight")
    print("  /realscore options - open the settings page")
    print("  /realscore debug - toggle debug output")
    print("  /realscore version - show the addon version")
end

SLASH_REALSCORE1 = "/realscore"
SLASH_REALSCORE2 = "/rscore"
SlashCmdList.REALSCORE = function(msg)
    local cmd, args = strtrim(msg or ""):match("^(%S*)%s*(.-)$")
    local fn = commands[cmd:lower()]
    if fn then fn(args) else PrintHelp() end
end
