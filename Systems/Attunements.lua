-- RealScore: raid attunements (ns.ATTUNEMENTS in Data/Ranks.lua), for the
-- Raid attunements milestone.
--
-- Your own come from completed quests. Another player's quests can't be
-- read, so theirs are only known when their RealScore shares them
-- (Systems/Share.lua), their Attune addon reports them
-- (Systems/AttuneAddon.lua), or they wear an item only the attunement quest
-- gives (proofItems, seen when scoring them); otherwise the milestone
-- shows "unknown".
--
-- Attunement tables: { [id] = true (attuned) / false (not) }; an id left out
-- is unknown.
local _, ns = ...

local IsQuestDoneFn = (C_QuestLog and C_QuestLog.IsQuestFlaggedCompleted) or IsQuestFlaggedCompleted

-- Quest ID -> true for every attunement quest, to spot turn-ins.
local ATTUNEMENT_QUESTS = {}
for _, attunement in ipairs(ns.ATTUNEMENTS) do
    for _, questID in ipairs(attunement.quests) do ATTUNEMENT_QUESTS[questID] = true end
end

-- Your own attunements, or nil if this client can't tell completed quests.
function ns.GetPlayerAttunements()
    if type(IsQuestDoneFn) ~= "function" then return nil end
    local result = {}
    for _, attunement in ipairs(ns.ATTUNEMENTS) do
        local done = false
        for _, questID in ipairs(attunement.quests) do
            if ns.IsTrue(ns.Call(IsQuestDoneFn, questID)) then done = true end
        end
        result[attunement.id] = done
    end
    return result
end

-- Item ID -> attunement id, for items only its quest gives (proofItems).
local PROOF_ITEMS = {}
for _, attunement in ipairs(ns.ATTUNEMENTS) do
    for _, itemID in ipairs(attunement.proofItems or {}) do PROOF_ITEMS[itemID] = attunement.id end
end

-- Attunements proven by gear seen this session: [name key] = { [id] = true }.
ns.attunementGearProof = {}

-- Records the attunements another player's worn gear proves, from a
-- ns:ScanGear result. Proof is kept for the session: taking the item off
-- doesn't undo the quest.
function ns.NoteAttunementGear(nameKey, scan)
    if not (nameKey and scan and scan.items) then return end
    for _, item in ipairs(scan.items) do
        local itemID = type(item.link) == "string" and tonumber(item.link:match("item:(%d+)"))
        local id = itemID and PROOF_ITEMS[itemID]
        if id then
            local proof = ns.attunementGearProof[nameKey] or {}
            ns.attunementGearProof[nameKey] = proof
            if not proof[id] then
                proof[id] = true
                ns:Debug(nameKey .. " wears item " .. itemID .. ": attuned (" .. id .. ")")
            end
        end
    end
end

-- Another player's attunements by name key (ns.UnitNameKey), or nil if
-- unknown: what their RealScore shared, with what their Attune addon
-- reported filling in the raids RealScore didn't say (RealScore reads the
-- quests themselves, so it wins where both say something). An attunement
-- proven by their gear is done whatever the others say: Attune can miss a
-- quest finished before it was installed.
function ns.GetKnownAttunements(nameKey)
    if not nameKey then return nil end
    local shared = ns.sharedScores and ns.sharedScores[nameKey]
    local fromShare = shared and shared.attunements
    local fromAttune = ns.GetAttuneAddonAttunements and ns.GetAttuneAddonAttunements(nameKey)
    local proof = ns.attunementGearProof[nameKey]
    if not proof and not (fromShare and fromAttune) then return fromShare or fromAttune end
    local merged = {}
    for _, attunement in ipairs(ns.ATTUNEMENTS) do
        local value = fromShare and fromShare[attunement.id]
        if value == nil and fromAttune then value = fromAttune[attunement.id] end
        if proof and proof[attunement.id] then value = true end
        merged[attunement.id] = value
    end
    return merged
end

-- Another player's attunements by unit, or nil if unknown.
function ns.GetOtherAttunements(unit)
    return ns.GetKnownAttunements(ns.UnitNameKey(unit))
end

-- Call when a player's attunements arrive or change: updates the stars of
-- their cached score and tells the tooltips.
function ns.OtherAttunementsChanged(nameKey)
    if not nameKey then return end
    ns.UpdateCachedAttunements(nameKey, ns.GetKnownAttunements(nameKey))
    ns:Fire("OTHER_ATTUNEMENTS", nameKey)
end

local function HasFlag(mask, flag)
    return math.floor(mask / flag) % 2 == 1
end

-- An attunement table as "<attuned flags>/<known flags>" for shared scores
-- ("1/1": attuned to Onyxia's Lair), or "-" for nil. The known flags let a
-- newer version tell "not attuned" from "this version didn't check".
function ns.EncodeAttunements(attunements)
    if not attunements then return "-" end
    local done, known = 0, 0
    for _, attunement in ipairs(ns.ATTUNEMENTS) do
        local value = attunements[attunement.id]
        if value ~= nil then
            known = known + attunement.flag
            if value then done = done + attunement.flag end
        end
    end
    return done .. "/" .. known
end

local MAX_MASK = 2 ^ 24 -- sanity limit

-- The attunement table for an encoded field, or nil if it is "-", empty or
-- malformed. Flags this version doesn't know are ignored.
function ns.DecodeAttunements(text)
    local done, known = (text or ""):match("^(%d+)/(%d+)$")
    done, known = tonumber(done), tonumber(known)
    if not done or done >= MAX_MASK or known >= MAX_MASK then return nil end
    local result = {}
    for _, attunement in ipairs(ns.ATTUNEMENTS) do
        if HasFlag(known, attunement.flag) then
            result[attunement.id] = HasFlag(done, attunement.flag)
        end
    end
    return result
end

-- Turning in an attunement quest: score again. The completed-quest flag may
-- lag the event a little, so check once more shortly after.
function ns:QUEST_TURNED_IN(questID)
    questID = ns.Num(questID)
    if not (questID and ATTUNEMENT_QUESTS[questID]) then return end
    self:Debug("Attunement quest " .. questID .. " turned in")
    self:Fire("PLAYER_CHANGED", "attunement")
    C_Timer.After(3, function() ns:Fire("PLAYER_CHANGED", "attunement") end)
end
ns:RegisterEventIfValid("QUEST_TURNED_IN")
