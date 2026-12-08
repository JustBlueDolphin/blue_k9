-- Run from the resource root with Lua 5.4+. Exercise the registered server callbacks.
local vector = {}
local function vec(x, y, z) return setmetatable({ x = x, y = y, z = z }, vector) end
function vector.__sub(a, b) return vec(a.x - b.x, a.y - b.y, a.z - b.z) end
function vector.__len(v) return math.sqrt(v.x * v.x + v.y * v.y + v.z * v.z) end

local function clone(value)
    if type(value) ~= 'table' then return value end
    local result = {}
    for k, v in pairs(value) do result[k] = clone(v) end
    return result
end

local callbacks, handlers, objects = {}, {}, {}
local location = vec(0, 0, 1)
local stock = { name = 'k9_training_weed', count = 2, metadata = { batch = 'clinic-7' } }
local world, stored, inventoryFull, failSpawn, failRemove, whileAdding = 3, nil, false, false, false, nil
local serial = 100
local inv = {}
function inv:GetSlot(_, slot) if slot == 4 then return stock end end
function inv:RemoveItem(_, name, n, metadata, slot)
    if failRemove then return false end
    assert(slot == 4 and name == stock.name and n == 1 and metadata.batch == stock.metadata.batch)
    stock.count = stock.count - n
    return true
end
function inv:CanCarryItem() return not inventoryFull end
function inv:AddItem(_, name, n, metadata)
    if whileAdding then whileAdding() end
    assert(name == stock.name and n == 1 and metadata.batch == stock.metadata.batch)
    stock.count = stock.count + n
    return true
end

local env = setmetatable({
    Config = { TrainingProps = { Enabled = true, MaxPlaced = 10, Models = { [stock.name] = 'blue_k9_weed' } } },
    exports = { ox_inventory = inv }, lib = { callback = { register = function(n, cb) callbacks[n] = cb end } },
    json = { encode = clone, decode = clone }, vec3 = vec,
    type = function(v) return getmetatable(v) == vector and 'vector3' or type(v) end,
    joaat = function(v) return v end,
    GetResourceKvpString = function() return stored end,
    SetResourceKvp = function(_, data) stored = data end,
    GetResourceState = function() return 'started' end,
    GetCurrentResourceName = function() return 'blue_k9' end,
    GetPlayerPed = function(src) return src end,
    GetEntityCoords = function() return location end, GetEntityHeading = function() return 45 end,
    GetEntityHealth = function() return 200 end, GetVehiclePedIsIn = function() return 0 end,
    GetPlayerRoutingBucket = function() return world end,
    CreateObjectNoOffset = function(model)
        if failSpawn then return 0 end
        serial = serial + 1
        objects[serial] = { model = model, state = { set = function(s, k, v) s[k] = v end } }
        return serial
    end,
    DoesEntityExist = function(handle) return handle == 1 or objects[handle] ~= nil end,
    Entity = function(handle) return objects[handle] end,
    SetEntityRoutingBucket = function(handle, value) objects[handle].bucket = value end,
    SetEntityHeading = function(handle, value) objects[handle].heading = value end,
    FreezeEntityPosition = function() end, SetEntityOrphanMode = function() end,
    DeleteEntity = function(handle) objects[handle] = nil handlers.entityRemoved(handle) end,
    AddEventHandler = function(name, cb) handlers[name] = cb end, CreateThread = function() end,
}, { __index = _G })

local function start()
    assert(loadfile('server/training_props.lua', 't', env))()
    return callbacks['blue_k9:server:placeAid'], callbacks['blue_k9:server:collectAid']
end
local place, pickup = start()
local floor = vec(0, 0.75, 0)
local function use() return place(1, 4, stock.name, floor) end

assert(place(1, 4, 'unrelated', floor) ~= true)
assert(place(1, 4, stock.name, vec(0, 10, 0)) ~= true)
assert(place(1, 4, stock.name, vec(0, 0, 0/0)) ~= true)
assert(place(1, 5, stock.name, floor) ~= true)
failSpawn = true
assert(use() ~= true and stock.count == 2 and not next(objects))
failSpawn, failRemove = false, true
assert(use() ~= true and stock.count == 2 and not next(objects))
failRemove = false
assert(use() == true and stock.count == 1)
assert(use() ~= true and stock.count == 1)
local nearby = env.K9TrainingProps.nearby(world, floor, 5)
assert(#nearby == 1 and nearby[1].item == stock.name)
local id = nearby[1].id
local _, entity = next(objects)
assert(entity.model == 'blue_k9_weed' and entity.bucket == world)
assert(entity.state.blueK9Aid.id == id and entity.state.blueK9Aid.heading == 45)
world = 7
assert(#env.K9TrainingProps.nearby(world, floor, 5) == 0 and pickup(1, id) ~= true)
world = 3
location = vec(10, 0, 1)
assert(pickup(1) ~= true)
location = vec(0, 0, 1)
inventoryFull = true
assert(pickup(1, id) ~= true and next(objects))
inventoryFull = false
handlers.onResourceStop('blue_k9')
assert(not next(objects))
place, pickup = start()
assert(next(objects) and #env.K9TrainingProps.nearby(world, floor, 5) == 1)
env.Config.TrainingProps.Enabled = false
assert(use() ~= true)
whileAdding = function() assert(pickup(1, id) ~= true) end
assert(pickup(1) == true and stock.count == 2)
assert(pickup(1, id) ~= true and not next(objects))
start()
assert(not next(objects) and #env.K9TrainingProps.nearby(world, floor, 5) == 0)

-- The stream-in callback may run before the entity handle exists on this client.
local clock, handle, model, heading, frozen = 0, 0, 'blue_k9_weed', nil, nil
local poseHandler
local client = setmetatable({
    Config = env.Config, exports = function() end, joaat = env.joaat,
    GetResourceState = function() return 'missing' end, AddEventHandler = function() end,
    AddStateBagChangeHandler = function(_, _, cb) poseHandler = cb end,
    GetGameTimer = function() return clock end, GetEntityFromStateBagName = function() return handle end,
    Wait = function(ms) clock, handle = clock + ms, 88 end,
    GetEntityModel = function() return model end,
    SetEntityHeading = function(_, value) heading = value end,
    FreezeEntityPosition = function(_, value) frozen = value end,
}, { __index = _G })
assert(loadfile('client/training_props.lua', 't', client))()
poseHandler('entity:111', 'blueK9Aid', { heading = 35 })
assert(clock > 0 and heading == 35 and frozen)
model = 'unrelated'
poseHandler('entity:222', 'blueK9Aid', { heading = 62 })
assert(heading == 35)
print('training_props_test: all passed')
