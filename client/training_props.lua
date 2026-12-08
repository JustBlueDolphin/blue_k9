local cfg = Config.TrainingProps or { Enabled = false, Models = {}, PickupCommand = 'k9pickup' }
local models, modelHashes = {}, {}
for _, model in pairs(cfg.Models) do
    models[#models + 1] = model
    modelHashes[joaat(model)] = true
end

-- Restored objects can be orphaned on the server until someone streams them in.
-- Apply their saved pose even when no owner was available for the initial RPCs.
AddStateBagChangeHandler('blueK9Aid', nil, function(bagName, _, aid)
    if type(aid) ~= 'table' or type(aid.heading) ~= 'number' then return end
    local deadline = GetGameTimer() + 10000
    local entity = GetEntityFromStateBagName(bagName)
    while entity == 0 and GetGameTimer() < deadline do
        Wait(50)
        entity = GetEntityFromStateBagName(bagName)
    end
    if entity ~= 0 and modelHashes[GetEntityModel(entity)] then
        SetEntityHeading(entity, aid.heading)
        FreezeEntityPosition(entity, true)
    end
end)

local function notifyResult(result, success)
    if result == true then return ClientBridge.notify(success, 'success') end
    ClientBridge.notify(type(result) == 'string' and result or 'The inventory is unavailable. Try again.', 'error')
end

exports('placeTrainingAid', function(data)
    if not cfg.Enabled then return ClientBridge.notify('Ground placement is disabled.', 'error') end
    if GetResourceState('ox_inventory') ~= 'started' then return ClientBridge.notify('Inventory is unavailable.', 'error') end
    if cache.vehicle then return ClientBridge.notify('Leave the vehicle to place a training aid.', 'error') end

    local model = cfg.Models[data.name]
    if not model or not IsModelInCdimage(joaat(model)) then
        return ClientBridge.notify('The training prop is unavailable. Check the blue_k9 stream files.', 'error')
    end

    local ped = PlayerPedId()
    local front = GetOffsetFromEntityInWorldCoords(ped, 0.0, 0.75, 0.0)
    local hit, _, point, normal = lib.raycast.fromCoords(front + vec3(0, 0, 0.4), front - vec3(0, 0, 1.6), 1)
    if not hit or normal.z < 0.8 then
        return ClientBridge.notify('Face a level patch of ground and use the aid again.', 'error')
    end

    exports.ox_inventory:useItem(data, function(used)
        if not used then return end
        local result = lib.callback.await('blue_k9:server:placeAid', false, used.slot, used.name, point)
        notifyResult(result, 'Training aid placed.')
    end)
end)

local function pickUp(id)
    local result = lib.callback.await('blue_k9:server:collectAid', false, id)
    notifyResult(result, 'Training aid collected.')
end

if cfg.PickupCommand and cfg.PickupCommand ~= '' then
    RegisterCommand(cfg.PickupCommand, function() pickUp() end, false)
end

local targetRegistered = false

local function registerTarget()
    if targetRegistered or #models == 0 then return end
    exports.ox_target:addModel(models, {{
        name = 'blue_k9:collectAid',
        label = 'Pick up training aid',
        icon = 'fa-solid fa-hand',
        distance = 2.0,
        canInteract = function(entity) return type(Entity(entity).state.blueK9Aid) == 'table' end,
        onSelect = function(target)
            local aid = Entity(target.entity).state.blueK9Aid
            if aid then pickUp(aid.id) end
        end,
    }})
    targetRegistered = true
end

if GetResourceState('ox_target') == 'started' then registerTarget() end
AddEventHandler('onClientResourceStart', function(name)
    if name == 'ox_target' then registerTarget() end
end)
AddEventHandler('onClientResourceStop', function(name)
    if name == 'ox_target' then targetRegistered = false end
end)
