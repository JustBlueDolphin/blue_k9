-- Dedicated K9 dog actions (sniff, bark/alert, sit, lay down, cruiser entry/exit) and stamina.
-- Dedicated K9 characters have their approved dog ped set via illenium-appearance / staff.

K9Ped = {}

local loopingAction = nil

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

---Seat the K9 ped into the rear seat of `veh` (or nearest vehicle within 5m).
---@param targetVeh number?
function K9Ped.enterVehicle(targetVeh)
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

    -- Prefer rear seats (1, 2) then front passenger (0)
    local seatOrder = { 1, 2, 0 }
    local chosenSeat = nil
    for i = 1, #seatOrder do
        local s = seatOrder[i]
        if IsVehicleSeatFree(veh, s) then
            chosenSeat = s
            break
        end
    end

    if not chosenSeat then
        ClientBridge.notify('No free seat available in that vehicle.', 'error')
        return
    end

    SetPedIntoVehicle(ped, veh, chosenSeat)
    Wait(100)
    K9Ped.playAction('carSit', true)
end

---Exit the vehicle the K9 ped is currently riding in.
function K9Ped.exitVehicle()
    local ped = PlayerPedId()
    if not IsPedInAnyVehicle(ped, false) then return end
    local veh = GetVehiclePedIsIn(ped, false)
    loopingAction = nil
    ClearPedTasks(ped)
    TaskLeaveVehicle(ped, veh, 0)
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
