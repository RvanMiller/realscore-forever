-- RealScore: the unknowns log, for finding what RealScore can't read yet.
-- Off unless turned on (/realscore unknowns on). While it is on, every item
-- RealScore sees (your gear, inspected players' gear, items you hover) is
-- checked once per session, and these are saved to RealScoreUnknowns, a
-- saved variable of its own (written at logout or /reload):
--
--   enchants : enchants whose text isn't understood, such as "Crusader"
--   stats    : stat keys from C_Item.GetItemStats that Data/Stats.lua doesn't
--              map to a RealScore stat (spell penetration, ...)
--   equip    : every kind of "Equip:" line seen, with its numbers as "#",
--              and the stat keys the game reported for that item. Lines
--              whose item reported no matching key are effects RealScore
--              can't score (procs) or stats GetItemStats leaves out.
--
-- RealScoreUnknowns = {
--   schema = 1,
--   enchants = { [enchant ID or text] = { text, enchantID, items, item, name, first, last } },
--   stats    = { [gameKey] = { value, items, item, name, first, last } },
--   equip    = { [pattern] = { text, keys, items, item, name, first, last } },
-- }
-- items: how many different items it was seen on; item and name: the first
-- item (item string and name); first and last: Unix times.
-- Shared entries (Systems/Telemetry.lua) are removed once the player confirms
-- they sent them. None of this identifies a player.
local _, ns = ...

local SCHEMA = 1
local MAX_ENTRIES = 1000 -- per list; keeps the file small

local checked = {} -- [item string] = true once checked this session

local EQUIP_PREFIX = type(ITEM_SPELL_TRIGGER_ONEQUIP) == "string" and ITEM_SPELL_TRIGGER_ONEQUIP or "Equip:"
local GetTooltipHyperlinkFn = C_TooltipInfo and C_TooltipInfo.GetHyperlink

local function Log()
    if type(RealScoreUnknowns) ~= "table" or RealScoreUnknowns.schema ~= SCHEMA then
        RealScoreUnknowns = { schema = SCHEMA, enchants = {}, stats = {}, equip = {} }
    end
    return RealScoreUnknowns
end

local function Count(t)
    local n = 0
    for _ in pairs(t) do n = n + 1 end
    return n
end

-- Adds or updates one entry of a list. fields: set only on a new entry.
local function Note(list, key, itemString, name, fields)
    local now = time()
    local entry = list[key]
    if entry then
        entry.items = (entry.items or 1) + 1
        entry.last = now
        return
    end
    if Count(list) >= MAX_ENTRIES then return end
    entry = { items = 1, item = itemString, name = name, first = now, last = now }
    for k, v in pairs(fields) do entry[k] = v end
    list[key] = entry
end

-- The game stat keys of an item, sorted and joined: "ITEM_MOD_STAMINA_SHORT,...".
local function KeyList(stats)
    local keys = {}
    for key in pairs(stats) do keys[#keys + 1] = key end
    table.sort(keys)
    return table.concat(keys, ",")
end

-- The "Equip:" lines of an item's tooltip data.
local function EquipLines(link)
    local lines = {}
    local data = ns.Call(GetTooltipHyperlinkFn, link)
    if type(data) ~= "table" or ns.IsSecret(data) or type(data.lines) ~= "table" then return lines end
    for _, line in ipairs(data.lines) do
        local text = line.leftText
        if type(text) == "string" and not ns.IsSecret(text) and text:sub(1, #EQUIP_PREFIX) == EQUIP_PREFIX then
            lines[#lines + 1] = (text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
        end
    end
    return lines
end

-- Checks one item for what RealScore can't read, once per session. Does
-- nothing unless the unknowns log is on. The item should be loaded.
function ns.CheckItemForUnknowns(link)
    if not (ns.db and ns.db.logUnknowns) or type(link) ~= "string" or ns.IsSecret(link) then return end
    local itemString = link:match("|H(item:[^|]+)|h") or link
    if checked[itemString] or not ns.EnsureItemLoaded(link) then return end
    checked[itemString] = true

    local log = Log()
    local name = link:match("|h%[(.-)%]|h")
    local stats = ns.GetItemStats(link)

    for key, value in pairs(stats) do
        if not ns.StatName(key) then
            Note(log.stats, key, itemString, name, { value = value })
        end
    end

    local enchant = ns.GetItemEnchant(link)
    if enchant and not enchant.stats then
        local id = ns.ItemEnchantID(link)
        Note(log.enchants, id or enchant.text, itemString, name, { text = enchant.text, enchantID = id })
    end

    local keys = KeyList(stats)
    for _, text in ipairs(EquipLines(link)) do
        local pattern = text:gsub("%d+%.?%d*", "#")
        Note(log.equip, pattern, itemString, name, { text = text, keys = keys })
    end
end

-- ------------------------------------------------------------
-- For /realscore unknowns
-- ------------------------------------------------------------

-- The log's lists, or nil if nothing is saved.
function ns.UnknownsLog()
    if type(RealScoreUnknowns) ~= "table" or RealScoreUnknowns.schema ~= SCHEMA then return nil end
    return RealScoreUnknowns
end

function ns.ClearUnknownsLog()
    RealScoreUnknowns = nil
    wipe(checked)
end

-- Turning it on checks items again, including ones already seen this session.
function ns.SetUnknownsLog(on)
    ns.db.logUnknowns = on
    if on then
        Log()
        wipe(checked)
        for _, slot in ipairs(ns.GEAR_SLOTS) do
            ns.CheckItemForUnknowns(ns.Call(GetInventoryItemLink, "player", slot.id))
        end
    end
end

ns.UNKNOWNS_MAX_ENTRIES = MAX_ENTRIES

-- ------------------------------------------------------------
-- For sharing (Systems/Telemetry.lua)
-- ------------------------------------------------------------

ns.UNKNOWNS_SCHEMA = SCHEMA
ns.UNKNOWNS_LISTS = { "enchants", "stats", "equip" }

-- Removes entries that were shared: { { list = "enchants", key = key, entry = entry }, ... }.
-- An entry found again later is added back, and goes into the next export.
function ns.RemoveSharedUnknowns(shared)
    local log = ns.UnknownsLog()
    if not log then return end
    for _, item in ipairs(shared) do
        local list = log[item.list]
        if list and list[item.key] == item.entry then list[item.key] = nil end
    end
end
