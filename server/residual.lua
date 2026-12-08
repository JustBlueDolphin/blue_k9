-- Server-side residual / lingering contraband scent & gunshot residue (GSR) tracker for blue_k9.
-- Records peak scent scores on players and vehicle compartments (both via live K9 scans and
-- immediate ox_inventory swapItems hooks when contraband is ditched) and decays them linearly.

K9Residual = {}

-- records[key] = { [catId] = { peak = number, t = number, duration = number, factor = number } }
-- Key formats:
--   Player:        'p:' .. tostring(src)
--   Vehicle trunk: 'vt:' .. cleanPlate
--   Vehicle cabin: 'vc:' .. cleanPlate
local records = {}

-- gunshotThrottle[src] = lastRecordedSec
local gunshotThrottle = {}

local swapHookId = nil

local allContrabandSkills = {}
do
    local enabledIds = BlueK9Logic.listEnabledCategories(Config.ScentCategories)
    for i = 1, #enabledIds do
        local id = enabledIds[i]
        local cat = Config.ScentCategories[id]
        if type(cat) == 'table' and not cat.isTracking and not cat.isApprehension then
            allContrabandSkills[#allContrabandSkills + 1] = id
        end
    end
end

local function nowSec()
    return GetGameTimer() / 1000.0
end

local function trimPlate(plate)
    if type(plate) ~= 'string' then return '' end
    return (plate:gsub('^%s*(.-)%s*$', '%1'))
end

---Observe raw category scores for a target key, updating lingering scent records when stronger.
---@param key string
---@param rawScores table<string, number>?
function K9Residual.observe(key, rawScores)
    local cfg = Config.ResidualScent
    if type(cfg) ~= 'table' or not cfg.Enabled then return end
    if type(key) ~= 'string' or key == '' or type(rawScores) ~= 'table' then return end

    local now = nowSec()
    local duration = tonumber(cfg.DurationSeconds) or 240
    local factor = tonumber(cfg.InitialFactor) or 0.60
    if duration <= 0 or factor <= 0 then return end

    local bucket = records[key]
    for catId, score in pairs(rawScores) do
        local s = tonumber(score) or 0.0
        if s > 0.0 then
            local currentDecayed = 0.0
            local existing = bucket and bucket[catId] or nil
            if existing then
                currentDecayed = BlueK9Logic.computeResidualScore(existing.peak, now - existing.t, existing.duration, existing.factor)
            end

            if s >= currentDecayed then
                if not bucket then
                    bucket = {}
                    records[key] = bucket
                end
                bucket[catId] = {
                    peak = s,
                    t = now,
                    duration = duration,
                    factor = factor,
                }
            end
        end
    end
end

---Record gunshot residue (GSR) in the 'firearms' scent category for a player (throttled per player).
---@param src number
function K9Residual.recordGunshot(src)
    local cfg = Config.ResidualScent
    if type(cfg) ~= 'table' or not cfg.Enabled then return end
    local gsr = cfg.GunshotResidue
    if type(gsr) ~= 'table' or not gsr.Enabled then return end
    if type(src) ~= 'number' or src <= 0 then return end

    local now = nowSec()
    local last = gunshotThrottle[src]
    if last and (now - last) < 3.0 then
        return
    end
    gunshotThrottle[src] = now

    local score = tonumber(gsr.Score) or 8.0
    local duration = tonumber(gsr.DurationSeconds) or 300
    if score <= 0 or duration <= 0 then return end

    local key = 'p:' .. tostring(src)
    local bucket = records[key]
    if not bucket then
        bucket = {}
        records[key] = bucket
    end

    bucket.firearms = {
        peak = score,
        t = now,
        duration = duration,
        factor = 1.0,
    }
end

---Return currently active (decayed) residual scent scores for `key`, pruning expired entries.
---@param key string
---@return table<string, number>
function K9Residual.getActiveScores(key)
    local out = {}
    local cfg = Config.ResidualScent
    if type(cfg) ~= 'table' or not cfg.Enabled then return out end
    if type(key) ~= 'string' or key == '' then return out end

    local bucket = records[key]
    if not bucket then return out end

    local now = nowSec()
    for catId, entry in pairs(bucket) do
        local val = BlueK9Logic.computeResidualScore(entry.peak, now - entry.t, entry.duration, entry.factor)
        if val > 0.0 then
            out[catId] = val
        else
            bucket[catId] = nil
        end
    end

    if next(bucket) == nil then
        records[key] = nil
    end

    return out
end

---Clear all residual scent & GSR records for a player (e.g. water wash or disconnect).
---@param src number
function K9Residual.clearPlayer(src)
    if not src then return end
    records['p:' .. tostring(src)] = nil
    gunshotThrottle[src] = nil
end

-- Register ox_inventory swapItems hook so ditching contraband leaves lingering scent immediately
-- even if no K9 scanned the suspect or vehicle beforehand.
if Bridge.inventory == 'ox' then
    local ok, hookId = pcall(function()
        return exports.ox_inventory:registerHook('swapItems', function(payload)
            local cfg = Config.ResidualScent
            if type(cfg) ~= 'table' or not cfg.Enabled then
                return true
            end
            if type(payload) ~= 'table' then
                return true
            end
            if payload.toInventory == payload.fromInventory then
                return true
            end

            local slot = payload.fromSlot
            if type(slot) ~= 'table' or type(slot.name) ~= 'string' then
                return true
            end

            local count = tonumber(payload.count) or tonumber(slot.count) or 1
            if count <= 0 then
                return true
            end

            local key = nil
            local fromType = payload.fromType
            if fromType == 'player' then
                local pSrc = tonumber(payload.fromInventory)
                if pSrc and pSrc > 0 then
                    key = 'p:' .. tostring(pSrc)
                end
            elseif fromType == 'trunk' and cfg.TrackVehicles then
                if type(payload.fromInventory) == 'string' then
                    local plate = trimPlate((payload.fromInventory:gsub('^trunk', '')))
                    if plate ~= '' then
                        key = 'vt:' .. plate
                    end
                end
            elseif fromType == 'glovebox' and cfg.TrackVehicles then
                if type(payload.fromInventory) == 'string' then
                    local plate = trimPlate((payload.fromInventory:gsub('^glove', '')))
                    if plate ~= '' then
                        key = 'vc:' .. plate
                    end
                end
            end

            if key and #allContrabandSkills > 0 then
                local rawScores = BlueK9Logic.scoreInventoryRaw(
                    { { name = slot.name, count = count } },
                    allContrabandSkills,
                    Config.ScentCategories,
                    1.0,
                    nil
                )
                K9Residual.observe(key, rawScores)
            end

            return true
        end)
    end)

    if ok then
        swapHookId = hookId
    end
end

RegisterNetEvent('blue_k9:server:gunshot', function()
    K9Residual.recordGunshot(source)
end)

AddEventHandler('playerDropped', function()
    K9Residual.clearPlayer(source)
end)

AddEventHandler('onResourceStop', function(resName)
    if resName ~= GetCurrentResourceName() then return end
    if swapHookId and Bridge.inventory == 'ox' then
        pcall(function()
            exports.ox_inventory:removeHooks(swapHookId)
        end)
        swapHookId = nil
    end
end)

-- Periodic garbage collection for expired vehicle/player residual scent records
CreateThread(function()
    while true do
        Wait(60000)
        local now = nowSec()
        for key, bucket in pairs(records) do
            for catId, entry in pairs(bucket) do
                local val = BlueK9Logic.computeResidualScore(entry.peak, now - entry.t, entry.duration, entry.factor)
                if val <= 0.0 then
                    bucket[catId] = nil
                end
            end
            if next(bucket) == nil then
                records[key] = nil
            end
        end
    end
end)
