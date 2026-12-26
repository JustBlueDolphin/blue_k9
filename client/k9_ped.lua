-- Dedicated K9 dog actions (sniff, bark/alert, sit, lay down, cruiser entry/exit) and stamina.
-- Dedicated K9 characters have their approved dog ped set via illenium-appearance / staff.

K9Ped = {}

local loopingAction = nil
local lastVehicleMoveMs = 0 -- when the dog last got in or started to get out

function K9Ped.isK9()
    return ClientBridge.isK9Ped(PlayerPedId())
end

function K9Ped.stopAction()
    loopingAction = nil
    ClearPedTasks(PlayerPedId())
end

---Play a configured K9 dog animation ('sniff', 'bark', 'sit', 'lay', 'carSit').
---@param actionName string
---@param silent boolean?
function K9Ped.playAction(actionName, silent)
    local anim = Config.K9Ped.Animations and Config.K9Ped.Animations[actionName]
    if type(anim) ~= 'table' or not anim.dict or not anim.clip then return end

    local ped = PlayerPedId()
    if not ClientBridge.isK9Ped(ped) then
        if not silent then
            ClientBridge.notify('You must be on a K9 ped to do that.', 'error')
        end
        return
    end

    -- Toggle off looping stances (sit / lay) if triggered again
    if not anim.duration and loopingAction == actionName then
        K9Ped.stopAction()
        return
    end

    if not lib.requestAnimDict(anim.dict, 3000) then return end

    local duration = tonumber(anim.duration) or -1
    local flag = tonumber(anim.flag) or 1
    TaskPlayAnim(ped, anim.dict, anim.clip, 8.0, -8.0, duration, flag, 0.0, false, false, false)

    if duration == -1 then
        loopingAction = actionName
    else
        loopingAction = nil
    end
end

---First free seat for a K9: rear seats (1, 2), then front passenger (0). Tells the player when there is none.
---@param veh number
---@return number?
local function pickSeat(veh)
    local seatOrder = { 1, 2, 0 }
    for i = 1, #seatOrder do
        local s = seatOrder[i]
        if IsVehicleSeatFree(veh, s) then return s end
    end
    ClientBridge.notify('No free seat available in that vehicle.', 'error')
end

---Seat the K9 ped into the rear seat of `veh` (or nearest vehicle within 5m) after a short progress bar.
---@param targetVeh number?
function K9Ped.enterVehicle(targetVeh)
    -- ox_lib would queue a second bar behind the running one
    if lib.progressActive() then return end

    local ped = PlayerPedId()
    if not ClientBridge.isK9Ped(ped) then
        ClientBridge.notify('You must be on a K9 ped to use K9 vehicle entry.', 'error')
        return
    end

    local veh = targetVeh
    if not veh or veh == 0 or not DoesEntityExist(veh) then
        veh = lib.getClosestVehicle(GetEntityCoords(ped), 5.0, false)
    end
    if not veh or veh == 0 or not DoesEntityExist(veh) then
        ClientBridge.notify('No vehicle nearby.', 'error')
        return
    end

    if not pickSeat(veh) then return end

    local reach = #(GetEntityCoords(ped) - GetEntityCoords(veh)) + 2.0
    local completed = lib.progressBar({
        duration = tonumber(Config.K9Ped.EnterVehicleMs) or 4000,
        label = 'Hopping in...',
        useWhileDead = false,
        allowSwimming = true, -- into a boat from the water
        canCancel = true,
        disable = {
            move = true,
            combat = true,
        },
    })
    if not completed then
        ClientBridge.notify('Vehicle entry cancelled.', 'inform')
        return
    end

    if #(GetEntityCoords(ped) - GetEntityCoords(veh)) > reach then
        ClientBridge.notify('That vehicle moved away.', 'error')
        return
    end

    -- Someone may have taken the seat while the bar ran
    local seat = pickSeat(veh)
    if not seat then return end

    lastVehicleMoveMs = GetGameTimer()
    SetPedIntoVehicle(ped, veh, seat)
    Wait(250) -- noshuff in qbx_smallresources seats the player once more in this time, which would end the pose
    loopingAction = nil -- still 'carSit' if the last ride ended without exitVehicle; playAction would toggle it off
    K9Ped.playAction('carSit', true)
end

---Exit the vehicle the K9 ped is currently riding in.
function K9Ped.exitVehicle()
    local ped = PlayerPedId()
    if not IsPedInAnyVehicle(ped, false) then return end
    local veh = GetVehiclePedIsIn(ped, false)
    if GetEntitySpeed(veh) > 2.0 then
        ClientBridge.notify('Wait until the vehicle has stopped.', 'error')
        return
    end
    lastVehicleMoveMs = GetGameTimer()
    loopingAction = nil
    ClearPedTasks(ped)
    TaskLeaveVehicle(ped, veh, 16) -- 16 = straight to the door: the exit animation is made for people and twists a dog
end

---Toggle K9 vehicle entry / exit for `targetVeh` (or nearest vehicle).
---@param targetVeh number?
function K9Ped.toggleVehicle(targetVeh)
    local ped = PlayerPedId()
    if not ClientBridge.isK9Ped(ped) then
        ClientBridge.notify('You must be on a K9 ped to use K9 vehicle entry.', 'error')
        return
    end

    if IsPedInAnyVehicle(ped, false) then
        K9Ped.exitVehicle()
        return
    end

    K9Ped.enterVehicle(targetVeh)
end

local function onVehicleKey()
    -- A blocked key still reports its press while the player is down, typing or in the pause menu
    if LocalPlayer.state.isDead or IsNuiFocused() or IsPauseMenuActive() then return end
    -- A double press must not send the dog straight out again, or start the exit over
    if GetGameTimer() - lastVehicleMoveMs < 1500 then return end

    -- Measured from a step ahead: between two parked cars the one the dog faces is meant
    local ahead = GetOffsetFromEntityInWorldCoords(cache.ped, 0.0, 1.0, 0.0)
    local veh = cache.vehicle or lib.getClosestVehicle(ahead, 5.0, false)
    if not veh then return end

    if not cache.vehicle and GetVehicleDoorLockStatus(veh) > 1 then
        ClientBridge.notify('That vehicle is locked.', 'error')
        return
    end

    K9Ped.toggleVehicle(veh)
end

---Without its exit animation, the game lets a dog out at the height of a person: it drops more than a metre, falls over
---and gets hurt.
---@param ped number
local function putOnGround(ped)
    if IsPedRagdoll(ped) then return end -- thrown through the windscreen

    local at = GetEntityCoords(ped)
    local found, ground = GetGroundZFor_3dCoord(at.x, at.y, at.z, true)
    if found and at.z - ground < 3.0 then
        SetEntityCoords(ped, at.x, at.y, ground, false, false, false, false)
    end
end

-- The game's entry animation is made for people, and the full-body sitting pose can keep it from reading its exit key:
-- on a K9 ped the enter / exit key (F) works through toggleVehicle instead.
CreateThread(function()
    local wasInside = false
    while true do
        if ClientBridge.isK9Ped(cache.ped) then
            DisableControlAction(0, 23, true)
            local pressed = IsDisabledControlJustPressed(0, 23)
            if cache.vehicle then pressed = IsControlJustPressed(0, 75) end
            if pressed then
                CreateThread(onVehicleKey) -- own thread, so the key stays blocked while the bar runs
            end

            -- Here and not in exitVehicle, because police scripts take players out of a vehicle in the same way
            local inside = IsPedInAnyVehicle(cache.ped, false)
            if wasInside and not inside then putOnGround(cache.ped) end
            wasInside = inside
            Wait(0)
        else
            Wait(250)
        end
    end
end)

-- Maintain infinite stamina while playing on a K9 ped if enabled
CreateThread(function()
    while true do
        if Config.K9Ped.InfiniteStamina and ClientBridge.isK9Ped(PlayerPedId()) then
            RestorePlayerStamina(PlayerId(), 100.0)
            Wait(1000)
        else
            Wait(2500)
        end
    end
end)
