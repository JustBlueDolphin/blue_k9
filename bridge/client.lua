-- Client-side helper bridge for blue_k9 (notifications, keybinds, K9 ped checks, LEO job check).

ClientBridge = {}

local allowedModelHashes = {}
for modelName, enabled in pairs(Config.K9Ped.AllowedModels or {}) do
    if enabled then
        allowedModelHashes[joaat(modelName)] = true
    end
end

---Same job rule as the server bridge.
local function isLeoJob(job)
    local access = Config.Access
    return (access.AllowedJobs or {})[job.name] == true or (access.AllowedJobTypes or {})[job.type or ''] == true
end

function ClientBridge.notify(description, ntype, title)
    lib.notify({
        title = title or 'K9 Unit',
        description = description,
        type = ntype or 'inform',
        duration = 4000,
    })
end

function ClientBridge.isK9Ped(ped)
    local p = ped or PlayerPedId()
    if not p or p == 0 or not DoesEntityExist(p) then return false end
    return allowedModelHashes[GetEntityModel(p)] == true
end

---Lightweight client check for showing Handler ox_target options (server always validates authoritatively).
---@return boolean
function ClientBridge.isOnDutyLeo()
    if GetResourceState('qbx_core') == 'started' then
        local ok, pd = pcall(function() return exports.qbx_core:GetPlayerData() end)
        if ok and type(pd) == 'table' and type(pd.job) == 'table' then
            return isLeoJob(pd.job) and pd.job.onduty == true
        end
    elseif GetResourceState('qb-core') == 'started' then
        local ok, pd = pcall(function() return exports['qb-core']:GetCoreObject().Functions.GetPlayerData() end)
        if ok and type(pd) == 'table' and type(pd.job) == 'table' then
            return isLeoJob(pd.job) and pd.job.onduty == true
        end
    elseif GetResourceState('es_extended') == 'started' then
        local ok, pd = pcall(function() return exports.es_extended:getSharedObject().GetPlayerData() end)
        if ok and type(pd) == 'table' and type(pd.job) == 'table' then
            return isLeoJob(pd.job)
        end
    end

    return false
end

---Register a keybind using blue_keybinds if present, otherwise standard ox_lib lib.addKeybind.
---@param name string
---@param description string
---@param defaultKey string?
---@param onPressed fun()
function ClientBridge.registerKeybind(name, description, defaultKey, onPressed)
    if type(defaultKey) ~= 'string' or defaultKey == '' then return end

    if GetResourceState('blue_keybinds') == 'started' then
        local cmd = 'blue_k9_bind_' .. name
        RegisterCommand(cmd, function()
            onPressed()
        end, false)
        local ok = pcall(function()
            exports.blue_keybinds:register(GetCurrentResourceName(), cmd, description, 'keyboard', defaultKey)
        end)
        if ok then return end
    end

    lib.addKeybind({
        name = 'blue_k9_' .. name,
        description = description,
        defaultKey = defaultKey,
        onPressed = onPressed,
    })
end
