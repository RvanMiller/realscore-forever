-- RealScore: equipment scanning. Reads each equipped item's stats with
-- C_Item.GetItemStats and sums them. Item data may not be cached yet (e.g.
-- right after login); such items are requested from the server and reported
-- as pending, and ns:ScanGearWhenReady waits for them.
local _, ns = ...

-- Equipment slots that count toward the score (shirt 4 and tabard 19 excluded).
-- Labels are English; tooltips translate them with ns.L (Epic gear milestone details).
ns.GEAR_SLOTS = {
    { id = 1,  label = "Head" },
    { id = 2,  label = "Neck" },
    { id = 3,  label = "Shoulder" },
    { id = 15, label = "Back" },
    { id = 5,  label = "Chest" },
    { id = 9,  label = "Wrist" },
    { id = 10, label = "Hands" },
    { id = 6,  label = "Waist" },
    { id = 7,  label = "Legs" },
    { id = 8,  label = "Feet" },
    { id = 11, label = "Finger 1" },
    { id = 12, label = "Finger 2" },
    { id = 13, label = "Trinket 1" },
    { id = 14, label = "Trinket 2" },
    { id = 16, label = "Main Hand" },
    { id = 17, label = "Off Hand" },
    { id = 18, label = "Ranged" },
}

local GetItemInfoFn = (C_Item and C_Item.GetItemInfo) or GetItemInfo
local GetItemStatsFn = (C_Item and C_Item.GetItemStats) or GetItemStats
local GetItemInfoInstantFn = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
local RequestLoadFn = C_Item and C_Item.RequestLoadItemDataByID

-- True if the client has this item's data; otherwise asks the server for it.
function ns.EnsureItemLoaded(link)
    if ns.Call(GetItemInfoFn, link) ~= nil then return true end
    local itemID = ns.Call(GetItemInfoInstantFn, link)
    if type(itemID) == "number" and not ns.IsSecret(itemID) then
        ns.Call(RequestLoadFn, itemID)
    end
    return false
end

-- Returns { [statKey] = value } for an item link (empty if it has no stats).
function ns.GetItemStats(link)
    local stats = {}
    local raw = ns.Call(GetItemStatsFn, link)
    if type(raw) ~= "table" or ns.IsSecret(raw) then return stats end
    for key, value in pairs(raw) do
        if type(key) == "string" and type(value) == "number" and not ns.IsSecret(value) then
            stats[key] = value
        end
    end
    return stats
end

local GetDetailedItemLevelFn = (C_Item and C_Item.GetDetailedItemLevelInfo) or GetDetailedItemLevelInfo

-- An item's quality (4 = epic), item level and equip location
-- ("INVTYPE_2HWEAPON", ...); each nil if unreadable. The item must be loaded.
function ns.ItemQualityLevel(link)
    local _, _, quality, itemLevel, _, _, _, _, equipLoc = ns.Call(GetItemInfoFn, link)
    itemLevel = ns.Num(ns.Call(GetDetailedItemLevelFn, link)) or ns.Num(itemLevel)
    if type(equipLoc) ~= "string" or ns.IsSecret(equipLoc) then equipLoc = nil end
    return ns.Num(quality), itemLevel, equipLoc
end

-- Scans a unit's equipment once. Returns:
--   { totals = { [statKey] = sum }, pending = n,
--     items = { {slot, label, link, stats, quality, itemLevel, equipLoc}, ... } }
-- An equipped item counts as pending until both its link and its data are
-- available. Right after an inspect, GetInventoryItemID already knows what is
-- worn, but GetInventoryItemLink can still return nil for some slots.
function ns:ScanGear(unit)
    unit = unit or "player"
    local result = { totals = {}, items = {}, pending = 0 }
    for _, slot in ipairs(ns.GEAR_SLOTS) do
        local link = ns.Call(GetInventoryItemLink, unit, slot.id)
        if type(link) ~= "string" or ns.IsSecret(link) then link = nil end
        local itemID = ns.Num(ns.Call(GetInventoryItemID, unit, slot.id))

        if link and ns.EnsureItemLoaded(link) then
            local stats = ns.GetItemStats(link)
            for key, value in pairs(stats) do
                result.totals[key] = (result.totals[key] or 0) + value
            end
            local quality, itemLevel, equipLoc = ns.ItemQualityLevel(link)
            result.items[#result.items + 1] = {
                slot = slot.id, label = slot.label, link = link, stats = stats,
                quality = quality, itemLevel = itemLevel, equipLoc = equipLoc,
            }
        elseif link or itemID then
            -- Something is worn here, but its link or data hasn't arrived yet.
            result.pending = result.pending + 1
            if itemID then ns.Call(RequestLoadFn, itemID) end
        end
    end
    return result
end

-- Scans, waiting up to ~5 seconds for uncached items, then calls callback(result).
-- If some items never load, result.pending is still > 0. Checks often: after
-- an inspect, links and item data usually arrive within a fraction of a second.
local SCAN_INTERVAL = 0.1
local SCAN_TRIES = 50

function ns:ScanGearWhenReady(unit, callback)
    ns.Retry(function(isLastTry)
        local result = ns:ScanGear(unit)
        if result.pending == 0 or isLastTry then
            callback(result)
            return true
        end
    end, SCAN_TRIES, SCAN_INTERVAL)
end

function ns:PLAYER_EQUIPMENT_CHANGED(slot)
    self:Debug("Equipment changed in slot " .. tostring(slot))
    self:Fire("PLAYER_CHANGED", "gear")
end
ns:RegisterEventIfValid("PLAYER_EQUIPMENT_CHANGED")
