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
end

local function CmdDebug()
    ns.db.debug = not ns.db.debug
    ns:Print("Debug " .. (ns.db.debug and "on" or "off") .. ".")
end

local function CmdVersion()
    ns:Print("Version " .. ns.version)
end

local commands = {
    stats = CmdStats,
    item = CmdItem,
    gs = CmdGearScore,
    debug = CmdDebug,
    version = CmdVersion,
}

local function PrintHelp()
    ns:Print("Commands:")
    print("  /realscore stats - your spec and summed gear stats")
    print("  /realscore stats items - same, with each item's stats")
    print("  /realscore item <item link> - raw stats the game reports for an item")
    print("  /realscore gs - toggle the traditional Gear Score")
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
