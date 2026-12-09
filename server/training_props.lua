-- One saved record represents one inventory item. OneSync handles visibility and
-- the K9 scanner reads the same record the pickup action consumes.
K9TrainingProps = {}
local cfg = Config.TrainingProps or { Enabled = false, Models = {} }
local saveKey = 'placed_training_aids_v1'
local stored = GetResourceKvpString(saveKey)
local placed = stored and json.decode(stored) or {}
local entities, entityIds, collecting = {}, {}, {}
local nextId, count = 0, 0

local function coordsOf(aid)
    return vec3(aid.x, aid.y, aid.z)
end

local function currentEntity(id)
    local entity = entities[id]
    if entity and DoesEntityExist(entity) then return entity end
end

local function spawnAid(id, aid)
    local entity = CreateObjectNoOffset(joaat(aid.model), aid.x, aid.y, aid.z, true, true, false)
    if not entity or entity == 0 or not DoesEntityExist(entity) then return false end
    SetEntityRoutingBucket(entity, aid.bucket)
    SetEntityOrphanMode(entity, 2)
    SetEntityHeading(entity, aid.heading)
    FreezeEntityPosition(entity, true)
    Entity(entity).state:set('blueK9Aid', {
        id = id,
        heading = aid.heading,
        item = aid.item,
        kind = aid.kind or 'pouch',
    }, true)
    entities[id] = entity
    entityIds[entity] = id
    return true
end

for id, aid in pairs(placed) do
    nextId = math.max(nextId, tonumber(id:match('^aid_(%d+)$')) or 0)
    count = count + 1
    spawnAid(id, aid)
end

local function playerOnFoot(src)
    if GetResourceState('ox_inventory') ~= 'started' then return end
    local ped = GetPlayerPed(src)
    if ped ~= 0 and DoesEntityExist(ped) and GetEntityHealth(ped) > 0 and GetVehiclePedIsIn(ped, false) == 0 then
        return ped
    end
end

---Look up a placed physical training aid by ID (used by physical sniffing drills & scent rag lock-on).
function K9TrainingProps.get(id)
    local aid = type(id) == 'string' and placed[id] or nil
    if not aid then return nil end
    return {
        id = id,
        item = aid.item,
        kind = aid.kind or 'pouch',
        coords = coordsOf(aid),
        bucket = aid.bucket,
    }
end

---Only nearby aids in this world may be collected or contribute to a scan.
function K9TrainingProps.nearby(bucket, origin, radius)
    local found = {}
    for id, aid in pairs(placed) do
        if aid.bucket == bucket then
            local point = coordsOf(aid)
            if #(origin - point) <= radius then
                found[#found + 1] = { id = id, item = aid.item, kind = aid.kind or 'pouch', coords = point }
            end
        end
    end
    return found
end

lib.callback.register('blue_k9:server:placeAid', function(src, slot, item, point)
    local ped = playerOnFoot(src)
    if not cfg.Enabled or not ped then return 'Ground placement is unavailable.' end
    if type(slot) ~= 'number' or slot < 1 or slot % 1 ~= 0 or type(item) ~= 'string'
        or not cfg.Models[item] or type(point) ~= 'vector3' or not (#(GetEntityCoords(ped) - point) <= 2.0) then
        return 'Use a training aid from your inventory on nearby ground.'
    end
    if count >= cfg.MaxPlaced then return 'Pick up an existing training aid before placing another.' end

    local bucket = GetPlayerRoutingBucket(src)
    if #K9TrainingProps.nearby(bucket, point, 0.22) > 0 then return 'Choose a clear spot for this aid.' end
    local inv = exports.ox_inventory
    local owned = inv:GetSlot(src, slot)
    if not owned or owned.name ~= item or owned.count < 1 then return 'The training aid has moved.' end

    nextId = nextId + 1
    local id = 'aid_' .. nextId
    local aid = {
        item = item, model = cfg.Models[item], kind = 'pouch', metadata = owned.metadata,
        x = point.x, y = point.y, z = point.z, heading = GetEntityHeading(ped), bucket = bucket,
    }
    if not spawnAid(id, aid) then return 'The prop could not be placed. Try again nearby.' end
    local ok, removed = pcall(function() return inv:RemoveItem(src, item, 1, owned.metadata, slot) end)
    if not ok or not removed then
        DeleteEntity(entities[id])
        entities[id] = nil
        return 'The training aid has moved.'
    end
    placed[id] = aid
    count = count + 1
    SetResourceKvp(saveKey, json.encode(placed))
    return true
end)

lib.callback.register('blue_k9:server:placeScentRag', function(src, slot, point)
    local ragCfg = cfg.ScentRag
    local ped = playerOnFoot(src)
    if not cfg.Enabled or not ragCfg or not ragCfg.Enabled or not ped then
        return 'Scent rag placement is unavailable.'
    end
    local ragItem = ragCfg.Item or 'k9_scent_rag'
    local ragModel = ragCfg.Model or 'prop_rag_01'
    if type(slot) ~= 'number' or slot < 1 or slot % 1 ~= 0 or type(point) ~= 'vector3'
        or not (#(GetEntityCoords(ped) - point) <= 2.2)
    then
        return 'Use the scent rag from your inventory on nearby ground.'
    end
    if count >= cfg.MaxPlaced then return 'Pick up an existing training aid before placing another.' end

    local bucket = GetPlayerRoutingBucket(src)
    if #K9TrainingProps.nearby(bucket, point, 0.22) > 0 then return 'Choose a clear spot for the scent rag.' end
    local inv = exports.ox_inventory
    local owned = inv:GetSlot(src, slot)
    if not owned or owned.name ~= ragItem or owned.count < 1 then return 'The scent rag has moved.' end

    nextId = nextId + 1
    local id = 'aid_' .. nextId
    local aid = {
        item = ragItem, model = ragModel, kind = 'scent_rag', metadata = owned.metadata,
        x = point.x, y = point.y, z = point.z, heading = GetEntityHeading(ped), bucket = bucket,
    }
    if not spawnAid(id, aid) then return 'The scent rag could not be placed. Try again nearby.' end
    local ok, removed = pcall(function() return inv:RemoveItem(src, ragItem, 1, owned.metadata, slot) end)
    if not ok or not removed then
        DeleteEntity(entities[id])
        entities[id] = nil
        return 'The scent rag has moved.'
    end
    placed[id] = aid
    count = count + 1
    SetResourceKvp(saveKey, json.encode(placed))
    if K9Tracking and K9Tracking.startRagTrail then
        K9Tracking.startRagTrail(src, id, point)
    end
    return true
end)

lib.callback.register('blue_k9:server:collectAid', function(src, requestedId)
    local ped = playerOnFoot(src)
    if not ped then return 'Stand beside the aid to pick it up.' end

    local origin = GetEntityCoords(ped)
    local nearby = K9TrainingProps.nearby(GetPlayerRoutingBucket(src), origin, 2.25)
    local id, nearest = nil, math.huge
    for _, match in ipairs(nearby) do
        local distance = #(origin - match.coords)
        if (requestedId == nil or requestedId == match.id) and distance < nearest then
            id, nearest = match.id, distance
        end
    end
    if not id or collecting[id] then return 'There is no available training aid within reach.' end
    local aid = placed[id]
    collecting[id] = true
    local inv = exports.ox_inventory
    local ok, added = pcall(function()
        return inv:CanCarryItem(src, aid.item, 1, aid.metadata) and inv:AddItem(src, aid.item, 1, aid.metadata)
    end)
    collecting[id] = nil
    if not ok then return 'Inventory is unavailable. Try again.' end
    if not added then return 'Make room in your inventory and try again.' end
    placed[id] = nil
    count = count - 1
    SetResourceKvp(saveKey, json.encode(placed))
    if aid.kind == 'scent_rag' and K9Tracking and K9Tracking.clearRagTrail then
        K9Tracking.clearRagTrail(id)
    end
    local entity = currentEntity(id)
    if entity then DeleteEntity(entity) end
    entities[id] = nil
    return true
end)

-- Recreate streamed entities removed by other resources or unavailable at startup.
AddEventHandler('entityRemoved', function(entity)
    local id = entityIds[entity]
    if id and entities[id] == entity then entities[id] = nil end
    entityIds[entity] = nil
end)

CreateThread(function()
    while true do
        Wait(15000)
        for id, aid in pairs(placed) do
            if not currentEntity(id) then spawnAid(id, aid) end
        end
    end
end)

AddEventHandler('onResourceStop', function(name)
    if name ~= GetCurrentResourceName() then return end
    for id in pairs(entities) do
        local entity = currentEntity(id)
        if entity then DeleteEntity(entity) end
    end
end)
