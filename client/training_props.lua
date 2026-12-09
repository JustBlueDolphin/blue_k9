-- Physical K9 training props & scent rag placement + ox_target interactions (zero commands).
local cfg = Config.TrainingProps or { Enabled = false, Models = {} }
local ragCfg = cfg.ScentRag or { Enabled = false, Item = 'k9_scent_rag', Model = 'prop_rag_01' }

local models, modelHashes = {}, {}
local function addModelName(model)
    if type(model) ~= 'string' or model == '' then return end
    local h = joaat(model)
    if not modelHashes[h] then
        modelHashes[h] = true
        models[#models + 1] = model
    end
end

for _, model in pairs(cfg.Models or {}) do
    addModelName(model)
end
if ragCfg.Enabled then
    addModelName(ragCfg.Model or 'prop_rag_01')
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

local function raycastGroundAhead()
    local ped = PlayerPedId()
    local front = GetOffsetFromEntityInWorldCoords(ped, 0.0, 0.75, 0.0)
    local hit, _, point, normal = lib.raycast.fromCoords(front + vec3(0, 0, 0.4), front - vec3(0, 0, 1.6), 1)
    if not hit or normal.z < 0.8 then
        return nil
    end
    return point
end

exports('placeTrainingAid', function(data)
    if not cfg.Enabled then return ClientBridge.notify('Ground placement is disabled.', 'error') end
    if GetResourceState('ox_inventory') ~= 'started' then return ClientBridge.notify('Inventory is unavailable.', 'error') end
    if cache.vehicle then return ClientBridge.notify('Leave the vehicle to place a training aid.', 'error') end

    local model = cfg.Models and cfg.Models[data.name]
    if not model or not IsModelInCdimage(joaat(model)) then
        return ClientBridge.notify('The training prop is unavailable. Check the blue_k9 stream files.', 'error')
    end

    local point = raycastGroundAhead()
    if not point then
        return ClientBridge.notify('Face a level patch of ground and use the aid again.', 'error')
    end

    exports.ox_inventory:useItem(data, function(used)
        if not used then return end
        local result = lib.callback.await('blue_k9:server:placeAid', false, used.slot, used.name, point)
        notifyResult(result, 'Training aid placed.')
    end)
end)

exports('useScentRag', function(data)
    if not cfg.Enabled or not ragCfg.Enabled then
        return ClientBridge.notify('Scent rag tracking drills are disabled.', 'error')
    end
    if GetResourceState('ox_inventory') ~= 'started' then
        return ClientBridge.notify('Inventory is unavailable.', 'error')
    end
    if cache.vehicle then
        return ClientBridge.notify('Leave the vehicle to place a scent rag.', 'error')
    end

    local ragModel = ragCfg.Model or 'prop_rag_01'
    if not IsModelInCdimage(joaat(ragModel)) then
        return ClientBridge.notify('The scent rag prop could not be loaded.', 'error')
    end

    local point = raycastGroundAhead()
    if not point then
        return ClientBridge.notify('Face a level patch of ground and use the scent rag again.', 'error')
    end

    exports.ox_inventory:useItem(data, function(used)
        if not used then return end
        local result = lib.callback.await('blue_k9:server:placeScentRag', false, used.slot, point)
        notifyResult(
            result,
            'Scent rag placed! Walk or run your trail — recording stops automatically when you pause.'
        )
    end)
end)

local function pickUp(id, isRag)
    local result = lib.callback.await('blue_k9:server:collectAid', false, id)
    notifyResult(result, isRag and 'Scent rag collected.' or 'Training aid collected.')
end

local targetRegistered = false

local function registerTarget()
    if targetRegistered or #models == 0 then return end
    exports.ox_target:addModel(models, {
        {
            name = 'blue_k9:collectAid',
            label = 'Pick up training aid',
            icon = 'fa-solid fa-hand',
            distance = 2.0,
            canInteract = function(entity)
                return type(Entity(entity).state.blueK9Aid) == 'table'
            end,
            onSelect = function(target)
                local aid = Entity(target.entity).state.blueK9Aid
                if aid then pickUp(aid.id, aid.kind == 'scent_rag') end
            end,
        },
        {
            name = 'blue_k9:sniffTrainingAid',
            label = 'K9: Sniff & Train Scent',
            icon = 'fa-solid fa-paw',
            distance = 2.2,
            canInteract = function(entity)
                local aid = Entity(entity).state.blueK9Aid
                return type(aid) == 'table' and aid.kind ~= 'scent_rag' and ClientBridge.isK9Ped(PlayerPedId())
            end,
            onSelect = function(target)
                local aid = Entity(target.entity).state.blueK9Aid
                if aid and K9Menu and K9Menu.runPhysicalDrill then
                    K9Menu.runPhysicalDrill(aid.id, aid.item)
                end
            end,
        },
        {
            name = 'blue_k9:sniffScentRag',
            label = 'K9: Sniff Scent Rag (Lock Trail)',
            icon = 'fa-solid fa-shoe-prints',
            distance = 2.4,
            canInteract = function(entity)
                local aid = Entity(entity).state.blueK9Aid
                if type(aid) ~= 'table' or aid.kind ~= 'scent_rag' then return false end
                if not ClientBridge.isK9Ped(PlayerPedId()) then return false end
                return (not Config.Tracking.RequireSkill) or BlueK9Logic.hasSkill(K9Scent.getOwnedSkills(), 'tracking')
            end,
            onSelect = function(target)
                local aid = Entity(target.entity).state.blueK9Aid
                if aid and K9Scent and K9Scent.lockTrack then
                    K9Scent.lockTrack({ kind = 'rag', ragId = aid.id })
                end
            end,
        },
        {
            name = 'blue_k9:trainScentRag',
            label = 'K9: Imprint Tracking Scent',
            icon = 'fa-solid fa-award',
            distance = 2.2,
            canInteract = function(entity)
                local aid = Entity(entity).state.blueK9Aid
                return type(aid) == 'table' and aid.kind == 'scent_rag' and ClientBridge.isK9Ped(PlayerPedId())
            end,
            onSelect = function(target)
                local aid = Entity(target.entity).state.blueK9Aid
                if aid and K9Menu and K9Menu.runPhysicalDrill then
                    K9Menu.runPhysicalDrill(aid.id, aid.item)
                end
            end,
        },
    })
    targetRegistered = true
end

if GetResourceState('ox_target') == 'started' then registerTarget() end
AddEventHandler('onClientResourceStart', function(name)
    if name == 'ox_target' then registerTarget() end
end)
AddEventHandler('onClientResourceStop', function(name)
    if name == 'ox_target' then targetRegistered = false end
end)
