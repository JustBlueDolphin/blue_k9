-- Run from the resource root with Lua 5.4+. A dog gets in after a progress bar, back seats first, and in and out with F.
local vector = {}
local function vec(x, z) return setmetatable({ x = x, y = 0, z = z or 0 }, vector) end
function vector.__sub(a, b) return vec(a.x - b.x) end
function vector.__len(v) return math.abs(v.x) end

local DOG, CAR, OTHER, ENTER, EXIT = 1, 2, 3, 23, 75
local at = { [DOG] = 0, [CAR] = 3, [OTHER] = -9 } -- the dog looks towards CAR
local taken, lock, model, clock = {}, 1, 'a_c_shepherd', 100000
local seat, pose, bars, notes, whileBar, finished, running = nil, nil, {}, {}, nil, true, false
local pressed, blocked, typing, threads = false, false, false, {}
local speed, height, ground, thrown = 0, 0, 0, false -- of the vehicle, of the dog, below the dog, through the windscreen
local cache, me = { ped = DOG, vehicle = false }, {}

local env = setmetatable({
    vec3 = function() end, joaat = function(name) return name end,
    cache = cache, LocalPlayer = { state = me },
    lib = {
        notify = function(note) notes[#notes + 1] = note.description end,
        requestAnimDict = function() return true end,
        getClosestVehicle = function(from, range)
            local best
            for _, car in ipairs({ CAR, OTHER }) do
                local gap = math.abs(at[car] - from.x)
                if gap < range then best, range = car, gap end
            end
            return best
        end,
        progressActive = function() return running end,
        progressBar = function(bar)
            bars[#bars + 1] = bar
            if whileBar then whileBar() end
            return finished
        end,
    },
    PlayerPedId = function() return DOG end, PlayerId = function() return 0 end,
    DoesEntityExist = function() return true end,
    GetEntityModel = function() return model end,
    GetEntityCoords = function(entity) return vec(at[entity], entity == DOG and height) end,
    GetOffsetFromEntityInWorldCoords = function(entity, _, forward) return vec(at[entity] + forward) end,
    GetGameTimer = function() return clock end,
    IsVehicleSeatFree = function(_, s) return not taken[s] end,
    GetVehicleDoorLockStatus = function() return lock end,
    IsPedInAnyVehicle = function() return seat ~= nil end, GetVehiclePedIsIn = function() return CAR end,
    SetPedIntoVehicle = function(_, veh, s) assert(veh == CAR, 'the wrong vehicle') seat = s end,
    TaskLeaveVehicle = function(_, _, flags)
        assert(flags == 16, 'no exit animation, it is made for people')
        seat, height = nil, 1.6 -- the height of a person
    end,
    GetEntitySpeed = function() return speed end, IsPedRagdoll = function() return thrown end,
    GetGroundZFor_3dCoord = function() return true, ground end,
    SetEntityCoords = function(entity, x, _, z) at[entity], height = x, z end,
    TaskPlayAnim = function(_, _, clip) pose = clip end, ClearPedTasks = function() pose = nil end,
    RestorePlayerStamina = function() end,
    DisableControlAction = function(_, key) blocked = blocked or key == ENTER end,
    IsDisabledControlJustPressed = function(_, key) return pressed and key == ENTER end,
    IsControlJustPressed = function(_, key) return pressed and key == EXIT end,
    IsNuiFocused = function() return typing end, IsPauseMenuActive = function() return false end,
    Wait = function() if coroutine.isyieldable() then coroutine.yield() end end,
    CreateThread = function(fn)
        threads[#threads + 1] = coroutine.create(fn)
        assert(coroutine.resume(threads[#threads]))
    end,
}, { __index = _G })
for _, path in ipairs({ 'config.lua', 'bridge/client.lua', 'client/k9_ped.lua' }) do assert(loadfile(path, 't', env))() end

---The seat the dog ends up in, starting outside. It has to sit down there every time, not every second time.
local function hop()
    seat, pose, bars, notes = nil, nil, {}, {}
    env.K9Ped.enterVehicle(CAR)
    assert((pose == 'sit') == (seat ~= nil), 'sits down when it is in, and only then')
    return seat
end

-- Back seats first, then the front passenger seat, after one bar of 3 to 5 seconds without an animation.
assert(hop() == 1 and #bars == 1 and not bars[1].anim)
assert(bars[1].duration >= 3000 and bars[1].duration <= 5000 and bars[1].canCancel)
taken = { [1] = true }
assert(hop() == 2)
taken = { [1] = true, [2] = true }
assert(hop() == 0)
taken = { [0] = true, [1] = true, [2] = true }
assert(not hop() and #bars == 0 and #notes == 1, 'a full vehicle shows no bar')

-- A config from before this setting still gets the bar.
taken, env.Config.K9Ped.EnterVehicleMs = {}, nil
assert(hop() == 1 and bars[1].duration == 4000)

-- What happens while the bar runs.
whileBar = function() taken[1] = true end
assert(hop() == 2, 'somebody took the first seat')
whileBar, taken = function() at[CAR] = 40 end, {}
assert(not hop() and #notes == 1, 'the vehicle drove off')
whileBar, at[CAR], finished = nil, 3, false
assert(not hop() and #notes == 1, 'cancelled')
finished, running = true, true
assert(not hop() and #bars == 0, 'no second bar behind the first')
running = false

---The frames until everything that was started is done.
local function frames()
    for _ = 1, 3 do
        for i = 1, #threads do
            if coroutine.status(threads[i]) == 'suspended' then assert(coroutine.resume(threads[i])) end
        end
        pressed = false
    end
    cache.vehicle = seat and CAR or false
    return seat
end

---One frame with F pressed `after` ms, then the rest.
local function press(after)
    clock = clock + (after or 5000)
    frames()
    bars, notes, pressed, blocked = {}, {}, true, false
    return frames()
end

-- F on a dog: the game never gets the key on foot, the bar takes its place. In a vehicle it gets the dog out.
assert(press() == 1 and #bars == 1 and blocked and pose == 'sit')
assert(press(300) == 1 and pose == 'sit', 'a double press leaves the dog in its seat')
assert(not press() and #bars == 0 and not pose, 'out again')
assert(not press(300) and #bars == 0, 'still getting out')
at[OTHER] = -2.9
assert(press() == 1 and not press(), 'the car it faces, not the closer one behind it')
assert(press() == 1 and pose == 'sit' and not press(), 'and once more')

-- Out with F or taken out by another script, the dog lands on its feet instead of dropping from the height of a person.
local function warp() env.TaskLeaveVehicle(DOG, CAR, 16) return frames() end
for _, out in ipairs({ press, warp }) do
    assert(press() == 1 and not out() and height == 0 and at[DOG] == 0)
end
ground = -10
assert(press() == 1 and not warp() and height == 1.6, 'no ground close below, as on a ship: it drops there')
ground, thrown = 0, true
assert(press() == 1 and not warp() and height == 1.6, 'thrown through the windscreen, it flies')
thrown, height = false, 0

assert(press() == 1)
speed = 2.1
assert(press() == 1 and #notes == 1 and pose == 'sit', 'stays in a moving vehicle')
speed = 0
assert(not press() and #notes == 0, 'and gets out when it stands')

lock = 2
assert(not press() and #bars == 0 and #notes == 1 and blocked, 'locked')
lock, me.isDead = 1, true
assert(not press() and #bars == 0 and blocked, 'down')
me.isDead, typing = nil, true
assert(not press() and #bars == 0, 'typing')
typing, at[CAR], at[OTHER] = false, 9, -9
assert(not press() and #notes == 0, 'nothing nearby: stay quiet')
at[CAR], model = 3, 'mp_m_freemode_01'
assert(not press() and not blocked, 'a person keeps the normal key')
print('k9_ped_test: all passed')
