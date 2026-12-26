-- Client Scent Mode controller for blue_k9.
-- Handles timed / toggleable Scent Mode, smooth ramp-up, optional screen filter & HUD,
-- nearby entity & ox_inventory drop gathering, tracking lock-on, and client exports.

K9Scent = {}

local scentActive = false
local scentStartedMs = 0
local scentDurationSec = 0
local scentRampSec = 0
local scentModeType = 'timed'
local scentRemainingSec = 0
local ownedSkills = {}
local skillData = {}
local activeRangeBonus = 0.0
local focusFilter = {}       -- map: [catId] = true when enabled in focus filter
local lockedTrack = nil      -- { identifier, label }
local hudVisible = false
local screenFilterApplied = false
local latchSlowToken = 0
local scentSession = 0 -- bumped per Scent Mode start, so loops from an older session stop

-- Hash-to-name lookup for weather modifiers
local weatherHashMap = {}
if Config.Weather and type(Config.Weather.Modifiers) == 'table' then
    for weatherName in pairs(Config.Weather.Modifiers) do
        if type(weatherName) == 'string' then
            weatherHashMap[joaat(weatherName)] = weatherName
        end
    end
end

local function getCurrentWeatherName()
    local hash = GetPrevWeatherTypeHashName()
    return weatherHashMap[hash] or 'CLEAR'
end

-- Excluded non-firearm weapon hashes for GSR detection
local excludedGsrWeapons = {}
if Config.ScentCategories and Config.ScentCategories.firearms and type(Config.ScentCategories.firearms.exclude) == 'table' then
    for weaponName, excluded in pairs(Config.ScentCategories.firearms.exclude) do
        if excluded == true and type(weaponName) == 'string' then
            excludedGsrWeapons[joaat(weaponName)] = true
        end
    end
end

-- Ground drops tracked from ox_inventory client events: activeDrops[dropId] = vec3
local activeDrops = {}

-- =============================================================================
-- ox_inventory Drop Sync
-- =============================================================================

local function recordDrop(dropId, data)
    if not dropId or type(data) ~= 'table' or not data.coords then return end
    local c = data.coords
    activeDrops[tostring(dropId)] = vec3(c.x, c.y, c.z)
end

RegisterNetEvent('ox_inventory:setPlayerInventory', function(currentDrops)
    activeDrops = {}
    if type(currentDrops) == 'table' then
        for dropId, data in pairs(currentDrops) do
            recordDrop(dropId, data)
        end
    end
end)

RegisterNetEvent('ox_inventory:createDrop', function(dropId, data)
    recordDrop(dropId, data)
end)

RegisterNetEvent('ox_inventory:removeDrop', function(dropId)
    if dropId then
        activeDrops[tostring(dropId)] = nil
    end
end)

-- =============================================================================
-- Skill & Focus State Helpers
-- =============================================================================

local function syncFocusDefaults(skills)
    local nextFocus = {}
    for i = 1, #skills do
        local id = skills[i]
        if focusFilter[id] == nil then
            nextFocus[id] = true
        else
            nextFocus[id] = focusFilter[id]
        end
    end
    focusFilter = nextFocus
end

local function recomputeRangeBonus()
    if not Config.Progression or not Config.Progression.Enabled then
        activeRangeBonus = 0.0
        return
    end
    local best = 0.0
    for i = 1, #ownedSkills do
        local id = ownedSkills[i]
        if focusFilter[id] ~= false then
            local prog = BlueK9Logic.getSkillProgress(skillData[id], Config.Progression)
            if prog.unlocked and prog.rangeBonus > best then
                best = prog.rangeBonus
            end
        end
    end
    activeRangeBonus = best
end

function K9Scent.getOwnedSkills()
    return ownedSkills
end

function K9Scent.getSkillData()
    return skillData
end

function K9Scent.setSkillProfile(skills, data)
    ownedSkills = type(skills) == 'table' and skills or {}
    skillData = type(data) == 'table' and data or {}
    syncFocusDefaults(ownedSkills)
    recomputeRangeBonus()
end

function K9Scent.setOwnedSkills(skills)
    ownedSkills = type(skills) == 'table' and skills or {}
    syncFocusDefaults(ownedSkills)
    recomputeRangeBonus()
end

function K9Scent.getFocusFilter()
    return focusFilter
end

function K9Scent.setFocusSkill(catId, enabled)
    focusFilter[catId] = enabled == true
    recomputeRangeBonus()
end

function K9Scent.getActiveFocusList()
    local list = {}
    for i = 1, #ownedSkills do
        local id = ownedSkills[i]
        if focusFilter[id] ~= false then
            list[#list + 1] = id
        end
    end
    return list
end

function K9Scent.isActive()
    return scentActive
end

function K9Scent.getLockedTrack()
    return lockedTrack
end

-- =============================================================================
-- HUD & Screen Effect
-- =============================================================================

local function applyScreenEffect(enable)
    local fx = Config.ScentMode.ScreenEffect
    if not fx or not fx.Enabled then return end
    if enable then
        if not screenFilterApplied then
            SetTimecycleModifier(fx.Modifier or 'hud_def_desat_cold_kill')
            SetTimecycleModifierStrength(tonumber(fx.Strength) or 0.25)
            screenFilterApplied = true
        end
    else
        if screenFilterApplied then
            ClearTimecycleModifier()
            screenFilterApplied = false
        end
    end
end

local function hideHud()
    if hudVisible then
        lib.hideTextUI()
        hudVisible = false
    end
end

local function updateHud()
    if not Config.ScentMode.ShowHud or not scentActive then
        hideHud()
        return
    end

    local labels = {}
    local activeList = K9Scent.getActiveFocusList()
    for i = 1, #activeList do
        local cat = Config.ScentCategories[activeList[i]]
        labels[#labels + 1] = cat and cat.label or activeList[i]
    end

    local parts = { 'K9 Scent Mode' }
    if scentModeType == 'timed' and scentDurationSec > 0 then
        parts[#parts + 1] = ('%ds'):format(math.max(0, math.ceil(scentRemainingSec)))
    else
        parts[#parts + 1] = 'ACTIVE'
    end

    if #labels > 0 then
        parts[#parts + 1] = table.concat(labels, ', ')
    end

    if lockedTrack and lockedTrack.label then
        parts[#parts + 1] = ('Track: %s'):format(lockedTrack.label)
    end

    lib.showTextUI(table.concat(parts, '  |  '), {
        position = Config.ScentMode.HudPosition or 'top-center',
        icon = 'fas fa-paw',
    })
    hudVisible = true
end

local function currentRampFactor()
    if scentRampSec <= 0 then return 1.0 end
    local elapsed = (GetGameTimer() - scentStartedMs) / 1000.0
    if elapsed >= scentRampSec then return 1.0 end
    if elapsed <= 0 then return 0.05 end
    return math.max(0.05, elapsed / scentRampSec)
end

-- =============================================================================
-- Candidate Gathering (Sent to Server for Authoritative Validation & Scanning)
-- =============================================================================

local function isVehicleDoorOrTrunkOpen(veh)
    for door = 0, 5 do
        if GetVehicleDoorAngleRatio(veh, door) > 0.12 then
            return true
        end
    end
    return false
end

local function collectVehicleOccupantServerIds(veh)
    local occ = {}
    local maxSeats = GetVehicleMaxNumberOfPassengers(veh)
    for seat = -1, maxSeats - 1 do
        local ped = GetPedInVehicleSeat(veh, seat)
        if ped and ped ~= 0 and IsPedAPlayer(ped) then
            local idx = NetworkGetPlayerIndexFromPed(ped)
            if idx ~= -1 then
                local srvId = GetPlayerServerId(idx)
                if srvId and srvId > 0 then
                    occ[#occ + 1] = srvId
                end
            end
        end
    end
    return occ
end

local function gatherScanCandidates()
    local k9Ped = PlayerPedId()
    local k9Coords = GetEntityCoords(k9Ped)
    local myPlayerId = PlayerId()
    local rangeBonus = activeRangeBonus or 0.0
    local weather = getCurrentWeatherName()
    local indoors = GetInteriorFromEntity(k9Ped) ~= 0
    local wMods = BlueK9Logic.getWeatherModifiers(weather, Config.Weather, indoors)
    local rangeMult = wMods.rangeMult or 1.0

    local players = {}
    if Config.ScentMode.ScanPlayers then
        local pRange = ((tonumber(Config.ScentMode.PlayerRange) or 18.0) + rangeBonus) * rangeMult
        local activePlayers = GetActivePlayers()
        for i = 1, #activePlayers do
            local pIdx = activePlayers[i]
            if pIdx ~= myPlayerId then
                local ped = GetPlayerPed(pIdx)
                if ped and ped ~= 0 and DoesEntityExist(ped) then
                    if #(k9Coords - GetEntityCoords(ped)) <= pRange then
                        players[#players + 1] = GetPlayerServerId(pIdx)
                    end
                end
            end
        end
    end

    local vehicles = {}
    if Config.ScentMode.ScanVehicles then
        local vehCfg = Config.ScentMode.Vehicles or {}
        local vRange = ((tonumber(Config.ScentMode.VehicleRange) or 16.0) + rangeBonus) * rangeMult
        local skipTraffic = vehCfg.SkipAmbientTraffic == true
        local maxPerScan = tonumber(vehCfg.MaxPerScan) or 12

        local pool = GetGamePool('CVehicle')
        local candidates = {}
        for i = 1, #pool do
            local veh = pool[i]
            if DoesEntityExist(veh) and NetworkGetEntityIsNetworked(veh) then
                local dist = #(k9Coords - GetEntityCoords(veh))
                if dist <= vRange then
                    local occ = collectVehicleOccupantServerIds(veh)
                    local popType = GetEntityPopulationType(veh)
                    local isAmbient = (popType >= 1 and popType <= 5)
                    local owned = Entity(veh).state.vehicleid ~= nil
                    if (not skipTraffic) or (not isAmbient) or #occ > 0 or owned then
                        local netId = NetworkGetNetworkIdFromEntity(veh)
                        if netId and netId > 0 then
                            candidates[#candidates + 1] = {
                                netId = netId,
                                open = isVehicleDoorOrTrunkOpen(veh),
                                occupants = occ,
                                dist = dist,
                            }
                        end
                    end
                end
            end
        end

        table.sort(candidates, function(a, b) return a.dist < b.dist end)
        for i = 1, math.min(#candidates, maxPerScan) do
            vehicles[#vehicles + 1] = {
                netId = candidates[i].netId,
                open = candidates[i].open,
                occupants = candidates[i].occupants,
            }
        end
    end

    local drops = {}
    if Config.ScentMode.ScanDrops then
        local dRange = ((tonumber(Config.ScentMode.DropRange) or 18.0) + rangeBonus) * rangeMult
        for dropId, coords in pairs(activeDrops) do
            if #(k9Coords - coords) <= dRange then
                drops[#drops + 1] = dropId
            end
        end
    end

    return {
        players = players,
        vehicles = vehicles,
        drops = drops,
        focus = K9Scent.getActiveFocusList(),
        weather = weather,
        indoors = indoors,
    }
end

-- =============================================================================
-- Scent Mode Lifecycle
-- =============================================================================

local function endScentModeLocal(message, ntype)
    scentActive = false
    scentRemainingSec = 0
    K9Vfx.clearAll()
    applyScreenEffect(false)
    hideHud()
    if message then
        ClientBridge.notify(message, ntype or 'inform')
    end
end

local function startLoops()
    scentSession = scentSession + 1
    local mySession = scentSession

    -- Visual tick (smooth ramp-up, distance fade, HUD countdown)
    CreateThread(function()
        while scentActive and scentSession == mySession do
            if scentModeType == 'timed' and scentDurationSec > 0 then
                local elapsed = (GetGameTimer() - scentStartedMs) / 1000.0
                scentRemainingSec = math.max(0.0, scentDurationSec - elapsed)
            end
            K9Vfx.tick(currentRampFactor())
            updateHud()
            Wait(200)
        end
        hideHud()
    end)

    -- Server scan loop
    CreateThread(function()
        local interval = tonumber(Config.ScentMode.ScanIntervalMs) or 1500
        if interval < 500 then interval = 500 end

        while scentActive and scentSession == mySession do
            local candidates = gatherScanCandidates()
            local res = lib.callback.await('blue_k9:server:scan', false, candidates)

            if not scentActive or scentSession ~= mySession then break end

            if not res or not res.active then
                if res and res.expired then
                    local cdMsg = (res.cooldown and res.cooldown > 0)
                        and ('Scent Mode ended (nose fatigue). Cooldown: %ds.'):format(res.cooldown)
                        or 'Scent Mode ended (nose fatigue).'
                    endScentModeLocal(cdMsg, 'inform')
                else
                    endScentModeLocal('Scent Mode deactivated.', 'inform')
                end
                break
            end

            if res.remaining then
                scentRemainingSec = res.remaining
            end
            if type(res.rangeBonus) == 'number' then
                activeRangeBonus = res.rangeBonus
            end

            K9Vfx.applyScan(res, currentRampFactor())
            Wait(interval)
        end
    end)
end

function K9Scent.reasonMessage(reason, cooldown)
    if reason == 'not_authorized' then
        return 'You are not authorized to use K9 Scent Mode.'
    elseif reason == 'not_k9_ped' then
        return 'You must be on a K9 dog ped to do that.'
    elseif reason == 'no_skills' then
        if Config.Skills and Config.Skills.Mode == 'certified' then
            return 'Your K9 is not trained in any scent categories yet. Ask a supervisor to certify you (/k9cert).'
        end
        return 'Your K9 is not trained in any scents yet. Sniff a placed training pouch or scent rag to start learning.'
    elseif reason == 'cooldown' then
        return ('Your K9 needs a moment to recover (%ds remaining).'):format(cooldown or 0)
    elseif reason == 'tracking_disabled' then
        return 'Human scent tracking is disabled.'
    elseif reason == 'no_tracking_skill' then
        return 'Your K9 is not trained in Human Scent Tracking.'
    elseif reason == 'too_far' then
        return 'Move closer to pick up that scent.'
    elseif reason == 'no_scent_found' then
        return 'No fresh human scent found nearby.'
    elseif reason == 'outside_training_zone' then
        return 'You must be inside a designated K9 training zone or kennel to run drills.'
    elseif reason == 'drill_cooldown' then
        return ('Your K9 needs a brief rest before the next drill (%ds remaining).'):format(cooldown or 0)
    elseif reason == 'learning_disabled' then
        return 'Self-training new scent skills is disabled. Contact a supervisor (/k9cert).'
    elseif reason == 'max_skills_reached' then
        local limit = tonumber(Config.Skills and Config.Skills.MaxSkills) or 0
        if limit > 0 then
            return ('Skill slots full (%d/%d). Forget an existing skill first to learn a new one.'):format(limit, limit)
        end
        return 'Maximum scent skills reached. Forget an existing skill first.'
    elseif reason == 'progression_disabled' then
        return 'Skill XP progression is currently disabled.'
    elseif reason == 'max_level' then
        return 'This scent skill is already mastered.'
    elseif reason == 'drill_cap_reached' then
        return 'Max drill rank reached — earn Field XP in Scent Mode to rank up further.'
    elseif reason == 'drill_failed' then
        return 'Training drill failed — stay focused and try again.'
    elseif reason == 'drill_too_fast' then
        return 'Training drill ended too quickly to count.'
    elseif reason == 'forget_disabled' then
        return 'Unlearning K9 skills is disabled on this server.'
    elseif reason == 'apprehension_disabled' then
        return 'K9 apprehension / leg-latch is disabled.'
    elseif reason == 'k9_down' then
        return 'You cannot do that while you are down.'
    elseif reason == 'no_apprehension_skill' then
        return 'Your K9 is not trained in Apprehension / Leg-Latch.'
    elseif reason == 'apprehension_cooldown' then
        return ('Your K9 needs a moment before lunging again (%ds remaining).'):format(cooldown or 0)
    elseif reason == 'target_in_vehicle' then
        return 'Cannot latch onto a suspect inside a vehicle.'
    elseif reason == 'target_immune' then
        return 'That suspect was just apprehended — wait a moment.'
    elseif reason == 'target_leo' then
        return 'Cannot apprehend an on-duty LEO officer.'
    elseif reason == 'no_target_nearby' then
        return 'No suspect on foot close enough to apprehend.'
    elseif reason == 'no_training_aid' then
        return 'Stand beside a placed physical training pouch or scent rag to train that scent.'
    elseif reason == 'handler_disabled' then
        return 'Handler interactions are disabled on this server.'
    end
    return 'Action could not be completed.'
end

---Toggle Scent Mode on or off.
---@param forceState boolean?
function K9Scent.toggle(forceState)
    local res = lib.callback.await('blue_k9:server:toggleScentMode', false, forceState)
    if not res then return end

    if res.active then
        if scentActive then return end
        scentActive = true
        scentStartedMs = GetGameTimer()
        scentModeType = res.mode or (Config.ScentMode.Mode or 'timed')
        scentDurationSec = tonumber(res.duration) or 0
        scentRemainingSec = scentDurationSec
        scentRampSec = tonumber(res.rampUp) or 0
        if type(res.skills) == 'table' or type(res.skillData) == 'table' then
            K9Scent.setSkillProfile(res.skills or ownedSkills, res.skillData or skillData)
        end

        applyScreenEffect(true)
        updateHud()
        startLoops()

        if scentModeType == 'timed' and scentDurationSec > 0 then
            ClientBridge.notify(('Scent Mode active for %ds.'):format(math.ceil(scentDurationSec)), 'success')
        else
            ClientBridge.notify('Scent Mode active.', 'success')
        end
    else
        if res.reason then
            ClientBridge.notify(K9Scent.reasonMessage(res.reason, res.cooldown), 'error')
            return
        end
        if scentActive then
            local cdMsg = (res.cooldown and res.cooldown > 0)
                and ('Scent Mode off. Cooldown: %ds.'):format(res.cooldown)
                or 'Scent Mode off.'
            endScentModeLocal(cdMsg, 'inform')
        end
    end
end

---Lock onto a suspect's scent (kind = 'nearest' | 'player' | 'vehicle').
---@param req table?
function K9Scent.lockTrack(req)
    if ClientBridge.isK9Ped(PlayerPedId()) then
        K9Ped.playAction('sniff', true)
    end
    local res = lib.callback.await('blue_k9:server:lockTrack', false, req or { kind = 'nearest' })
    if not res or not res.ok then
        ClientBridge.notify(K9Scent.reasonMessage(res and res.reason), 'error')
        return false
    end

    lockedTrack = res.lockedTrack
    ClientBridge.notify(('Locked onto %s. Enter Scent Mode to follow the trail.'):format(lockedTrack.label or 'scent'), 'success')
    updateHud()
    return true
end

function K9Scent.clearTrack()
    lib.callback.await('blue_k9:server:clearTrack', false)
    lockedTrack = nil
    ClientBridge.notify('Tracking lock cleared.', 'inform')
    updateHud()
end

---Lunge / leg-latch apprehension on `targetServerId` (or the closest suspect on foot).
---@param targetServerId number?
function K9Scent.apprehend(targetServerId)
    if not Config.Apprehension or not Config.Apprehension.Enabled then
        ClientBridge.notify(K9Scent.reasonMessage('apprehension_disabled'), 'error')
        return false
    end

    local bestSrvId = tonumber(targetServerId)
    if not bestSrvId then
        local k9Ped = PlayerPedId()
        local k9Coords = GetEntityCoords(k9Ped)
        local myPlayerId = PlayerId()
        local searchRange = (tonumber(Config.Apprehension.MaxRange) or 2.8) + 0.4

        local bestDist = searchRange + 0.01
        local activePlayers = GetActivePlayers()
        for i = 1, #activePlayers do
            local pIdx = activePlayers[i]
            if pIdx ~= myPlayerId then
                local ped = GetPlayerPed(pIdx)
                if ped and ped ~= 0 and DoesEntityExist(ped)
                    and not IsPedDeadOrDying(ped, true)
                    and not IsPedInAnyVehicle(ped, false)
                then
                    local dist = #(k9Coords - GetEntityCoords(ped))
                    if dist <= searchRange and dist < bestDist then
                        bestDist = dist
                        bestSrvId = GetPlayerServerId(pIdx)
                    end
                end
            end
        end
    end

    if not bestSrvId then
        ClientBridge.notify(K9Scent.reasonMessage('no_target_nearby'), 'error')
        return false
    end

    local res = lib.callback.await('blue_k9:server:apprehend', false, bestSrvId)
    if not res or not res.ok then
        ClientBridge.notify(K9Scent.reasonMessage(res and res.reason, res and res.cooldown), 'error')
        return false
    end

    local anim = Config.Apprehension.Animation
    if type(anim) == 'table' and anim.dict and anim.clip and lib.requestAnimDict(anim.dict, 2000) then
        TaskPlayAnim(
            PlayerPedId(),
            anim.dict,
            anim.clip,
            8.0, -8.0,
            tonumber(anim.duration) or 1200,
            tonumber(anim.flag) or 48,
            0.0, false, false, false
        )
    end

    ClientBridge.notify('Latched onto suspect!', 'success')
    return true
end

-- =============================================================================
-- Server Push Events & Swimming Trail Wash
-- =============================================================================

RegisterNetEvent('blue_k9:client:skillsUpdated', function(skills, data)
    K9Scent.setSkillProfile(skills, data)
    ClientBridge.notify('Your K9 scent skills have been updated.', 'inform')
    updateHud()
end)

RegisterNetEvent('blue_k9:client:skillProgress', function(info)
    if type(info) ~= 'table' then return end
    K9Scent.setSkillProfile(info.skills or ownedSkills, info.skillData or skillData)
    if info.leveledUp then
        local cat = info.catId and Config.ScentCategories[info.catId] or nil
        local catLabel = (cat and cat.label) or tostring(info.catId or 'Scent')
        local lvl = tonumber(info.level) or 1
        local lvlDef = Config.Progression and Config.Progression.Levels and Config.Progression.Levels[lvl] or nil
        local rankLabel = (type(lvlDef) == 'table' and lvlDef.label) or ('Lv.' .. tostring(lvl))
        ClientBridge.notify(('K9 Rank Up! %s reached Lv.%d %s!'):format(catLabel, lvl, rankLabel), 'success')
    end
    updateHud()
end)

RegisterNetEvent('blue_k9:client:trackUpdated', function(track)
    lockedTrack = track
    updateHud()
end)

RegisterNetEvent('blue_k9:client:notify', function(msg, ntype)
    if type(msg) == 'string' and msg ~= '' then
        ClientBridge.notify(msg, ntype or 'inform')
    end
end)

RegisterNetEvent('blue_k9:client:praised', function(handlerName, reducedSec)
    local who = (type(handlerName) == 'string' and handlerName ~= '') and handlerName or 'Your handler'
    if (tonumber(reducedSec) or 0) > 0 then
        ClientBridge.notify(('%s praised you! Scent recovery boosted (-%ds cooldown).'):format(who, reducedSec), 'success')
    else
        ClientBridge.notify(('%s petted and praised you! Good dog!'):format(who), 'success')
    end
end)

RegisterNetEvent('blue_k9:client:handlerVehicle', function(vehNetId, action)
    if action == 'exit' then
        K9Ped.exitVehicle()
        return
    end
    local veh = (vehNetId and vehNetId > 0 and NetworkDoesNetworkIdExist(vehNetId))
        and NetworkGetEntityFromNetworkId(vehNetId) or nil
    K9Ped.enterVehicle(veh)
end)

-- Received by a suspect when a Police K9 successfully latches onto their leg
RegisterNetEvent('blue_k9:client:latched', function(params)
    local p = type(params) == 'table' and params or {}
    local ped = PlayerPedId()
    if not ped or ped == 0 or not DoesEntityExist(ped) or IsPedInAnyVehicle(ped, false) then
        return
    end

    local tripMs = math.max(200, math.floor(tonumber(p.tripDurationMs) or 1500))
    SetPedToRagdoll(ped, tripMs, tripMs, 0, false, false, false)

    local dmg = math.floor(tonumber(p.damage) or 0)
    if dmg > 0 then
        local curHealth = GetEntityHealth(ped)
        if curHealth > 105 then
            SetEntityHealth(ped, math.max(105, curHealth - dmg))
        end
    end

    ClientBridge.notify('A Police K9 latched onto your leg!', 'error')

    local slowMs = math.floor(tonumber(p.slowDurationMs) or 0)
    local slowRate = tonumber(p.slowMoveRate) or 0.72
    if slowMs > 0 and slowRate < 1.0 then
        latchSlowToken = latchSlowToken + 1
        local myToken = latchSlowToken
        CreateThread(function()
            local endsAt = GetGameTimer() + slowMs
            while latchSlowToken == myToken and GetGameTimer() < endsAt do
                SetPedMoveRateOverride(PlayerPedId(), slowRate)
                Wait(0)
            end
            if latchSlowToken == myToken then
                SetPedMoveRateOverride(PlayerPedId(), 1.0)
            end
        end)
    end
end)

-- Lightweight gunshot listener for residual GSR (throttled to once every 4000ms)
if Config.ResidualScent and Config.ResidualScent.Enabled
    and Config.ResidualScent.GunshotResidue and Config.ResidualScent.GunshotResidue.Enabled
then
    CreateThread(function()
        local lastGsrMs = 0
        local lastWeapon, lastAmmo = nil, 0
        while true do
            local ped = cache.ped
            local now = GetGameTimer()
            if (now - lastGsrMs) < 4000 then
                lastWeapon = nil
                Wait(500)
            elseif IsPedArmed(ped, 4) then
                local weapon = GetSelectedPedWeapon(ped)
                local ammo = GetAmmoInPedWeapon(ped, weapon)
                -- IsPedShooting lasts one frame; the ammo drop catches a shot fired while this loop slept
                local fired = IsPedShooting(ped) or (weapon == lastWeapon and ammo < lastAmmo)
                lastWeapon, lastAmmo = weapon, ammo
                if fired and not excludedGsrWeapons[weapon] then
                    lastGsrMs = now
                    TriggerServerEvent('blue_k9:server:gunshot')
                end
                Wait((IsControlPressed(0, 24) or IsPlayerFreeAiming(cache.playerId)) and 0 or 250)
            else
                lastWeapon = nil
                Wait(500)
            end
        end
    end)
end

-- Notify server once when player enters deep swimming water (washes away tracking trail & residual scent)
CreateThread(function()
    local wasSwimming = false
    while true do
        local watchWater = (Config.Tracking and Config.Tracking.Enabled and Config.Tracking.WaterBreaksTrail)
            or (Config.ResidualScent and Config.ResidualScent.Enabled and Config.ResidualScent.WaterClearsResidual)
        if watchWater then
            local ped = PlayerPedId()
            local swimming = IsPedSwimming(ped) or IsPedSwimmingUnderWater(ped)
            if swimming and not wasSwimming then
                wasSwimming = true
                TriggerServerEvent('blue_k9:server:waterWash')
            elseif not swimming and wasSwimming then
                wasSwimming = false
            end
            Wait(1500)
        else
            Wait(5000)
        end
    end
end)

-- =============================================================================
-- Keybinds & Client Exports (Zero Player Chat Commands — Pure RP & Keybinds)
-- =============================================================================

if Config.Apprehension and Config.Apprehension.Enabled then
    ClientBridge.registerKeybind('apprehension', 'K9: Apprehension / Leg-Latch', Config.Keybinds.Apprehension, function()
        K9Scent.apprehend()
    end)
end

if Config.Tracking and Config.Tracking.Enabled then
    ClientBridge.registerKeybind('track', 'K9: Sniff Nearest Scent Trail', Config.Keybinds.Track, function()
        K9Scent.lockTrack({ kind = 'nearest' })
    end)
end

ClientBridge.registerKeybind('scent_mode', 'K9: Toggle Scent Mode', Config.Keybinds.ScentMode, function()
    -- Not a K9 and not in Scent Mode: the key belongs to something else, so stay quiet.
    if not scentActive and not ClientBridge.isK9Ped(cache.ped) and #ownedSkills == 0 then return end
    K9Scent.toggle()
end)

ClientBridge.registerKeybind('bark_alert', 'K9: Bark / Alert', Config.Keybinds.BarkAlert, function()
    K9Ped.playAction('bark')
end)

AddEventHandler('onResourceStop', function(res)
    if res == GetCurrentResourceName() then
        endScentModeLocal()
        if latchSlowToken > 0 then
            latchSlowToken = latchSlowToken + 1
            SetPedMoveRateOverride(PlayerPedId(), 1.0)
        end
    end
end)

exports('IsScentModeActive', function()
    return K9Scent.isActive()
end)

exports('ToggleScentMode', function(forceState)
    K9Scent.toggle(forceState)
end)

exports('GetSkills', function()
    return K9Scent.getOwnedSkills()
end)

exports('IsK9Ped', function(ped)
    return ClientBridge.isK9Ped(ped)
end)
