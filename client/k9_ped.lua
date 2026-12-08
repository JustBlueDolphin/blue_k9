-- Optional built-in K9 ped toggle & dog actions (sniff, bark/alert, sit, lay down, vehicle entry).
-- Completely dormant if Config.K9Ped.Enabled == false.

K9Ped = {}

local activeK9Form = false
local savedSnapshot = nil
local currentBreedId = nil
local loopingAction = nil

local function isBreedAvailable(breed)
    if type(breed) ~= 'table' or type(breed.model) ~= 'string' or breed.model == '' then
        return false
    end
    if breed.optional and not IsModelInCdimage(joaat(breed.model)) then
        return false
    end
    return true
end

local function findBreed(breedId)
    local breeds = Config.K9Ped.Breeds or {}
    if breedId then
        for i = 1, #breeds do
            if breeds[i].id == breedId and isBreedAvailable(breeds[i]) then
                return breeds[i]
            end
        end
    end
    for i = 1, #breeds do
        if isBreedAvailable(breeds[i]) then
            return breeds[i]
        end
    end
    return breeds[1]
end

function K9Ped.isInForm()
    return activeK9Form
end

function K9Ped.getCurrentBreed()
    return currentBreedId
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
            ClientBridge.notify('You must be in K9 form to do that.', 'error')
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

---Swap into a K9 dog ped (preserving human appearance snapshot).
---@param breedId string?
---@return boolean
function K9Ped.enter(breedId)
    if not Config.K9Ped.Enabled then
        ClientBridge.notify('Built-in K9 ped swapping is disabled in config.', 'error')
        return false
    end

    local breed = findBreed(breedId or currentBreedId)
    if not breed or not breed.model then
        ClientBridge.notify('No K9 breed is configured.', 'error')
        return false
    end

    if not activeK9Form and not ClientBridge.isK9Ped(PlayerPedId()) then
        savedSnapshot = ClientBridge.snapshotAppearance()
    end

    local modelHash = joaat(breed.model)
    if not lib.requestModel(modelHash, 5000) then
        ClientBridge.notify(('Failed to load K9 model: %s'):format(breed.model), 'error')
        return false
    end

    SetPlayerModel(PlayerId(), modelHash)
    SetModelAsNoLongerNeeded(modelHash)

    local ped = PlayerPedId()
    SetPedDefaultComponentVariation(ped)
    if type(breed.components) == 'table' then
        for i = 1, #breed.components do
            local c = breed.components[i]
            if type(c) == 'table' then
                SetPedComponentVariation(ped, c[1] or 0, c[2] or 0, c[3] or 0, 0)
            end
        end
    end

    local maxHealth = tonumber(Config.K9Ped.MaxHealth) or 200
    SetEntityMaxHealth(ped, maxHealth)
    SetEntityHealth(ped, maxHealth)

    activeK9Form = true
    currentBreedId = breed.id
    loopingAction = nil

    lib.callback('blue_k9:server:setBreed', false, function() end, breed.id)
    ClientBridge.notify(('Switched to %s.'):format(breed.label), 'success')
    return true
end

---Restore the player's human character appearance.
function K9Ped.exit()
    if not activeK9Form then return end

    if K9Scent and K9Scent.isActive and K9Scent.isActive() then
        K9Scent.toggle(false)
    end

    loopingAction = nil
    activeK9Form = false

    if savedSnapshot then
        ClientBridge.restoreAppearance(savedSnapshot)
        savedSnapshot = nil
    end

    ClientBridge.notify('Returned to human form.', 'inform')
end

---Toggle K9 ped form on or off (verifying K9 authorization on server first).
---@param breedId string?
function K9Ped.toggle(breedId)
    if not Config.K9Ped.Enabled then return end
    if activeK9Form and (not breedId or breedId == currentBreedId) then
        K9Ped.exit()
        return
    end

    local state = lib.callback.await('blue_k9:server:getState', false)
    if not state or not state.authorized then
        ClientBridge.notify('You are not authorized to operate as a police K9.', 'error')
        return
    end

    K9Ped.enter(breedId or state.breed)
end

---Put the K9 ped into the rear seat of the nearest vehicle, or exit if already inside one.
function K9Ped.toggleVehicle()
    local ped = PlayerPedId()
    if not ClientBridge.isK9Ped(ped) then
        ClientBridge.notify('You must be in K9 form to use K9 vehicle entry.', 'error')
        return
    end

    if IsPedInAnyVehicle(ped, false) then
        local veh = GetVehiclePedIsIn(ped, false)
        ClearPedTasks(ped)
        TaskLeaveVehicle(ped, veh, 0)
        return
    end

    local coords = GetEntityCoords(ped)
    local veh = lib.getClosestVehicle(coords, 5.0, false)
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

-- Maintain infinite stamina while in built-in K9 form if enabled
CreateThread(function()
    while true do
        if activeK9Form and Config.K9Ped.Enabled and Config.K9Ped.InfiniteStamina then
            RestorePlayerStamina(PlayerId(), 100.0)
            Wait(1000)
        else
            Wait(2500)
        end
    end
end)

AddEventHandler('onResourceStop', function(res)
    if res == GetCurrentResourceName() and activeK9Form and savedSnapshot then
        ClientBridge.restoreAppearance(savedSnapshot)
        savedSnapshot = nil
        activeK9Form = false
    end
end)
