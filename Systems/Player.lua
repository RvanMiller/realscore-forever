-- RealScore: keeps the player's own score up to date in ns.playerResult
-- (same shape as ns:GetUnitScore results) for the character sheet and
-- tooltips. Recalculated shortly after gear or talent changes; several
-- changes close together (e.g. swapping a whole set) are handled once.
local _, ns = ...

local REFRESH_DELAY = 0.5   -- seconds to wait for more changes
local PENDING_RETRY = 3     -- seconds before retrying when items weren't loaded
local MAX_PENDING_RETRIES = 3

ns.playerResult = nil

local scheduled = false
local pendingRetries = 0

local function Refresh()
    scheduled = false
    ns:GetUnitScore("player", nil, function(result)
        if result.error then return end
        ns.playerResult = result
        ns:Fire("PLAYER_SCORE_UPDATED", result)

        -- Right after login some item data, enchants or talent text may not have loaded yet.
        local talentsLoading = result.talents and result.talents.unloaded > 0
        local scan = result.scan
        if (scan.pending > 0 or scan.enchantsPending > 0 or talentsLoading)
            and pendingRetries < MAX_PENDING_RETRIES then
            pendingRetries = pendingRetries + 1
            C_Timer.After(PENDING_RETRY, function() ns:RefreshPlayerScore() end)
        else
            pendingRetries = 0
        end
    end)
end

function ns:RefreshPlayerScore()
    if scheduled then return end
    scheduled = true
    C_Timer.After(REFRESH_DELAY, Refresh)
end

ns:On("LOGIN", function()
    ns:RefreshPlayerScore()
    -- Talent data can arrive a little after login: check again shortly.
    C_Timer.After(3, function() ns:RefreshPlayerScore() end)
end)
ns:On("PLAYER_CHANGED", function() ns:RefreshPlayerScore() end)
