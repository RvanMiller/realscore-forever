-- RealScore: equipment scanning. Reads each equipped item's stats with
-- C_Item.GetItemStats and sums them. Item data may not be cached yet (e.g.
-- right after login); such items are requested from the server and reported
-- as pending, and ns:ScanGearWhenReady waits for them.
local _, ns = ...

-- Equipment slots that count toward the score (shirt 4 and tabard 19 excluded).
-- Labels are English for now; localization is planned for Phase 6.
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

-- Scans a unit's equipment once. Returns:
--   { totals = { [statKey] = sum }, items = { {slot, label, link, stats}, ... }, pending = n }
function ns:ScanGear(unit)
    unit = unit or "player"
    local result = { totals = {}, items = {}, pending = 0 }
    for _, slot in ipairs(ns.GEAR_SLOTS) do
        local link = ns.Call(GetInventoryItemLink, unit, slot.id)
        if type(link) == "string" and not ns.IsSecret(link) then
            if ns.EnsureItemLoaded(link) then
                local stats = ns.GetItemStats(link)
                for key, value in pairs(stats) do
                    result.totals[key] = (result.totals[key] or 0) + value
                end
                result.items[#result.items + 1] = { slot = slot.id, label = slot.label, link = link, stats = stats }
            else
                result.pending = result.pending + 1
            end
        end
    end
    return result
end

-- Scans, waiting up to ~5 seconds for uncached items, then calls callback(result).
-- If some items never load, result.pending is still > 0.
function ns:ScanGearWhenReady(unit, callback)
    ns.Retry(function(isLastTry)
        local result = ns:ScanGear(unit)
        if result.pending == 0 or isLastTry then
            callback(result)
            return true
        end
    end)
end

function ns:PLAYER_EQUIPMENT_CHANGED(slot)
    self:Debug("Equipment changed in slot " .. tostring(slot))
    if self.OnPlayerChanged then self:OnPlayerChanged("gear") end
end
ns:RegisterEventIfValid("PLAYER_EQUIPMENT_CHANGED")
