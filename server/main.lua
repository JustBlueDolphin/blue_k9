-- Main server logic for blue_k9:
--   - Authoritative K9 skill learning, XP progression & supervisor certification
--   - Authoritative Scent Mode timer & cooldown tracking
--   - Secure server-side inventory / vehicle / drop / trail scanning (never exposes raw item names)
--   - Third-party server exports

local sessions = {}              -- sessions[src] = { startedAt, expiresAt, mode }
local cooldowns = {}             -- cooldowns[src] = readyAtSeconds
local drillCooldowns = {}        -- drillCooldowns[src] = readyAtSeconds
local activeDrills = {}          -- activeDrills[src] = { catId = string, startedAt = number }
local fieldXpLock = {}           -- fieldXpLock[src] = { [targetKey] = readyAtSeconds }
local lockedTracks = {}          -- lockedTracks[src] = { identifier = string, label = string }
local praiseCooldowns = {}       -- praiseCooldowns[k9Src] = readyAtSeconds
local lastScan = {}              -- lastScan[src] = { at = GetGameTimer(), result } of the last scan answered
local apprehensionCooldowns = {} -- apprehensionCooldowns[src] = readyAtSeconds
local apprehensionImmunity = {}  -- apprehensionImmunity[targetSrc] = readyAtSeconds

local allowedModelHashes = {}
for modelName, enabled in pairs(Config.K9Ped.AllowedModels or {}) do
    if enabled then
        allowedModelHashes[joaat(modelName)] = true
    end
end

local allContrabandSkills = {}
do
    local enabledIds = BlueK9Logic.listEnabledCategories(Config.ScentCategories)
    for i = 1, #enabledIds do
        local id = enabledIds[i]
        local cat = Config.ScentCategories[id]
        if type(cat) == 'table' and not cat.isTracking and not cat.isApprehension then
            allContrabandSkills[#allContrabandSkills + 1] = id
        end
    end
end

local function trimPlate(plate)
    if type(plate) ~= 'string' then return '' end
    return (plate:gsub('^%s*(.-)%s*$', '%1'))
end

local function filterDummyItems(items)
    local dummySet = Config.TrainingDecoy and Config.TrainingDecoy.DummyItems
    if type(dummySet) ~= 'table' or type(items) ~= 'table' then return {} end
    local out = {}
    for i = 1, #items do
        local item = items[i]
        if type(item) == 'table' and type(item.name) == 'string' and dummySet[item.name] == true then
            out[#out + 1] = item
        end
    end
    return out
end

---Evaluate a target player's scent hits, honoring IgnoreLeoPlayers, TrainingDecoy, Masking, Weather & ResidualScent.
---@param targetSrc number
---@param activeSkills string[]
---@param mult number
---@param maxCats number
---@param skillData table
---@param includeContainers boolean
---@return { id: string, intensity: number }[]
local function evaluatePlayerTarget(targetSrc, activeSkills, mult, maxCats, skillData, includeContainers)
    local isLeo = Bridge.isOnDutyLeo(targetSrc)

    if Config.ScentMode.IgnoreLeoPlayers and isLeo then
        local decoyCfg = Config.TrainingDecoy
        if decoyCfg and decoyCfg.Enabled and decoyCfg.AlwaysSmellDummyItemsOnLeo then
            local items = Bridge.getPlayerItems(targetSrc, includeContainers)
            local dummyItems = filterDummyItems(items)
            if #dummyItems == 0 then return {} end
            return BlueK9Logic.evaluateInventory(dummyItems, activeSkills, Config.ScentCategories, mult, maxCats, skillData, Config.Progression, Config.Masking)
        end
        return {}
    end

    local items = Bridge.getPlayerItems(targetSrc, includeContainers)
    local pKey = 'p:' .. tostring(targetSrc)
    if K9Residual and Config.ResidualScent and Config.ResidualScent.Enabled and #allContrabandSkills > 0 then
        local rawScores = BlueK9Logic.scoreInventoryRaw(items, allContrabandSkills, Config.ScentCategories, 1.0, Config.Masking)
        K9Residual.observe(pKey, rawScores)
    end
    local resScores = K9Residual and K9Residual.getActiveScores(pKey) or nil
    return BlueK9Logic.evaluateInventory(items, activeSkills, Config.ScentCategories, mult, maxCats, skillData, Config.Progression, Config.Masking, resScores)
end

local function nowSec()
    return GetGameTimer() / 1000.0
end

local function dist3(a, b)
    local dx, dy, dz = a.x - b.x, a.y - b.y, a.z - b.z
    return math.sqrt(dx * dx + dy * dy + dz * dz)
end

local function isK9PedServer(src)
    local ped = GetPlayerPed(src)
    if not ped or ped == 0 or not DoesEntityExist(ped) then return false end
    return allowedModelHashes[GetEntityModel(ped)] == true
end

local function cloneSkillData(srcMap)
    local copy = {}
    if type(srcMap) ~= 'table' then return copy end
    for id, entry in pairs(srcMap) do
        if type(entry) == 'table' then
            copy[id] = {
                unlocked = entry.unlocked == true,
                xp = tonumber(entry.xp) or 0,
                unlockXp = tonumber(entry.unlockXp) or 0,
            }
        end
    end
    return copy
end

---Resolve both unlocked skill IDs and full skillData map for `src`.
---@param src number
---@return string[] unlockedSkills, table skillData
local function resolveSkillProfile(src)
    local mode = Config.Skills.Mode or 'learn'
    if mode == 'all' then
        local allIds = BlueK9Logic.listEnabledCategories(Config.ScentCategories)
        local identifier = Bridge.getIdentifier(src)
        local profile = identifier and K9DB.get(identifier) or nil
        local data = BlueK9Logic.normalizeSkillData(profile and profile.skillData or nil, allIds, Config.ScentCategories, 0)
        return allIds, data
    end

    local identifier = Bridge.getIdentifier(src)
    local profile = identifier and K9DB.get(identifier) or nil
    if profile then
        local data = BlueK9Logic.normalizeSkillData(profile.skillData, profile.skills, Config.ScentCategories, Config.Skills.MaxSkills)
        return BlueK9Logic.listUnlockedSkills(data, Config.ScentCategories), data
    end

    local defaultData = BlueK9Logic.normalizeSkillData(nil, Config.Skills.DefaultSkills or {}, Config.ScentCategories, Config.Skills.MaxSkills)
    return BlueK9Logic.listUnlockedSkills(defaultData, Config.ScentCategories), defaultData
end

---Save a K9's own progress and return the skills that count right now.
---Mode 'all' lends every skill: what was never learned stays locked in the saved profile, only its XP is kept.
---@param src number
---@param identifier string
---@param data table
---@param updatedBy string
---@return string[] skills, table skillData
local function saveOwnProgress(src, identifier, data, updatedBy)
    if Config.Skills.Mode == 'all' then
        local saved = K9DB.get(identifier)
        for id, entry in pairs(data) do
            local learned = saved and saved.skillData[id]
            entry.unlocked = learned ~= nil and learned.unlocked == true
        end
    end
    K9DB.save(identifier, {
        characterName = Bridge.getPlayerName(src),
        skillData = data,
        updatedBy = updatedBy,
    })
    return resolveSkillProfile(src)
end

---Skill data after the skills of a K9 were picked (certified, self-selected or set by another script).
---A picked skill keeps its XP or gets `grantXp`, progress on skills never learned stays, a learned skill left out goes.
---@param existingData table
---@param skills string[]
---@param grantXp number?
---@return table
local function pickSkills(existingData, skills, grantXp)
    local nextData = {}
    for id, entry in pairs(cloneSkillData(existingData)) do
        if not entry.unlocked then nextData[id] = entry end
    end
    local unlockReq = Config.Progression and Config.Progression.Training and Config.Progression.Training.UnlockXpRequired or 60
    local picked = BlueK9Logic.sanitizeSkills(skills, Config.ScentCategories, Config.Skills.MaxSkills)
    for i = 1, #picked do
        local prev = existingData[picked[i]]
        nextData[picked[i]] = { unlocked = true, xp = grantXp or prev and prev.xp or 0, unlockXp = unlockReq }
    end
    return nextData
end

local function maxRangeBonusForSkills(activeSkills, skillData)
    if not Config.Progression or not Config.Progression.Enabled then return 0.0 end
    local best = 0.0
    for i = 1, #activeSkills do
        local id = activeSkills[i]
        local prog = BlueK9Logic.getSkillProgress(skillData[id], Config.Progression)
        if prog.unlocked and prog.rangeBonus > best then
            best = prog.rangeBonus
        end
    end
    return best
end

local function isInTrainingZone(src)
    local zones = Config.Progression and Config.Progression.Training and Config.Progression.Training.Zones
    if type(zones) ~= 'table' or #zones == 0 then
        return true
    end
    local ped = GetPlayerPed(src)
    if not ped or ped == 0 then return false end
    local coords = GetEntityCoords(ped)
    for i = 1, #zones do
        local z = zones[i]
        if type(z) == 'table' and z.coords then
            local radius = tonumber(z.radius) or 15.0
            if dist3(coords, z.coords) <= radius then
                return true
            end
        end
    end
    return false
end

---Award live Field XP with anti-farm per-target cooldown.
---@param src number
---@param catId string
---@param targetKey string
---@param amount number
local function awardFieldXp(src, catId, targetKey, amount)
    local prog = Config.Progression
    if not prog or not prog.Enabled then return end
    local fcfg = prog.FieldXp
    if not fcfg or not fcfg.Enabled then return end

    local gain = tonumber(amount) or 0
    if gain <= 0 then return end

    local now = nowSec()
    local locks = fieldXpLock[src]
    if not locks then
        locks = {}
        fieldXpLock[src] = locks
    end

    local key = catId .. ':' .. targetKey
    if locks[key] and locks[key] > now then
        return
    end

    local identifier = Bridge.getIdentifier(src)
    if not identifier then return end

    local _, currentData = resolveSkillProfile(src)
    local dataCopy = cloneSkillData(currentData)
    local res = BlueK9Logic.applySkillXp(dataCopy, catId, gain, false, prog, Config.ScentCategories, Config.Skills.MaxSkills)
    if not res.ok then return end

    locks[key] = now + (tonumber(fcfg.TargetCooldownSeconds) or 300)

    local skills, skillData = saveOwnProgress(src, identifier, dataCopy, 'field_xp')

    TriggerClientEvent('blue_k9:client:skillProgress', src, {
        catId = catId,
        xpGain = gain,
        leveledUp = res.leveledUp == true,
        level = res.level,
        skills = skills,
        skillData = skillData,
    })
end

local function stopSession(src, reason)
    local session = sessions[src]
    if not session then return 0 end
    sessions[src] = nil

    local now = nowSec()
    local elapsed = math.max(0.0, now - session.startedAt)
    local cd = BlueK9Logic.computeCooldown(
        elapsed,
        Config.ScentMode.DurationSeconds or 45,
        Config.ScentMode.CooldownSeconds or 0,
        Config.ScentMode.ProportionalCooldown == true
    )

    if cd > 0 then
        cooldowns[src] = now + cd
    end

    if Config.Debug then
        print(('[blue_k9] Scent Mode ended for src=%s (%s), cooldown=%ds'):format(tostring(src), tostring(reason), cd))
    end

    return cd
end

---Get the caller's full K9 status (skills, skillData, authorization, active scent state, cooldown, tracking lock).
lib.callback.register('blue_k9:server:getState', function(src)
    local authorized = Bridge.isAuthorizedK9(src)
    local supervisor = Bridge.isSupervisor(src)
    local identifier = Bridge.getIdentifier(src)
    local profile = identifier and K9DB.get(identifier) or nil
    local skills, skillData = {}, {}
    if authorized then
        skills, skillData = resolveSkillProfile(src)
    end
    local now = nowSec()

    local session = sessions[src]
    local remaining = 0
    if session then
        if session.expiresAt and now >= session.expiresAt then
            stopSession(src, 'expired')
            session = nil
        elseif session.expiresAt then
            remaining = math.max(0, math.ceil(session.expiresAt - now))
        end
    end

    local cdRem = 0
    if cooldowns[src] and cooldowns[src] > now then
        cdRem = math.ceil(cooldowns[src] - now)
    end

    local drillCdRem = 0
    if drillCooldowns[src] and drillCooldowns[src] > now then
        drillCdRem = math.ceil(drillCooldowns[src] - now)
    end

    return {
        authorized = authorized,
        offDuty = not authorized and Bridge.isAuthorizedK9(src, false),
        isSupervisor = supervisor,
        identifier = identifier,
        skills = skills,
        skillData = skillData,
        breed = profile and profile.breed or nil,
        scentActive = session ~= nil,
        scentRemaining = remaining,
        cooldownRemaining = cdRem,
        drillCooldownRemaining = drillCdRem,
        lockedTrack = lockedTracks[src],
    }
end)

---Toggle Scent Mode on or off with full server-side validation and cooldown enforcement.
lib.callback.register('blue_k9:server:toggleScentMode', function(src, forceState)
    local session = sessions[src]
    local wantActive
    if type(forceState) == 'boolean' then
        wantActive = forceState
    else
        wantActive = (session == nil)
    end

    if not wantActive then
        local cd = stopSession(src, 'manual')
        return { active = false, cooldown = cd }
    end

    if session then
        local now = nowSec()
        local rem = session.expiresAt and math.max(0, session.expiresAt - now) or 0
        return { active = true, duration = rem, rampUp = 0 }
    end

    if not Bridge.isAuthorizedK9(src) then
        return { active = false, reason = 'not_authorized' }
    end

    if Config.ScentMode.RequireK9Ped and not isK9PedServer(src) then
        return { active = false, reason = 'not_k9_ped' }
    end

    local skills, skillData = resolveSkillProfile(src)
    if #skills == 0 then
        return { active = false, reason = 'no_skills' }
    end

    local now = nowSec()
    if cooldowns[src] and cooldowns[src] > now then
        return {
            active = false,
            reason = 'cooldown',
            cooldown = math.ceil(cooldowns[src] - now),
        }
    end

    local mode = Config.ScentMode.Mode or 'timed'
    local baseDuration = tonumber(Config.ScentMode.DurationSeconds) or 45
    local duration = BlueK9Logic.computeScentDuration(baseDuration, skills, skillData, Config.Progression)
    local expiresAt = nil
    if mode == 'timed' and duration > 0 then
        expiresAt = now + duration
    end

    sessions[src] = {
        startedAt = now,
        expiresAt = expiresAt,
        mode = mode,
    }

    return {
        active = true,
        mode = mode,
        duration = expiresAt and duration or 0,
        rampUp = tonumber(Config.ScentMode.RampUpSeconds) or 0,
        skills = skills,
        skillData = skillData,
    }
end)

---Filter a K9's owned skills by an optional client focus-filter list.
local function resolveActiveScanSkills(ownedSkills, focusFilter)
    if not Config.Skills.AllowFocusFilter or type(focusFilter) ~= 'table' or #focusFilter == 0 then
        return ownedSkills
    end

    local allowedSet = {}
    for i = 1, #ownedSkills do
        allowedSet[ownedSkills[i]] = true
    end

    local filtered = {}
    local seen = {}
    for i = 1, #focusFilter do
        local id = focusFilter[i]
        if type(id) == 'string' and allowedSet[id] and not seen[id] then
            seen[id] = true
            filtered[#filtered + 1] = id
        end
    end

    return filtered
end

---One scent scan for `src`, run by the callback below.
local function scan(src, payload)
    local session = sessions[src]
    if not session then
        return { active = false }
    end

    local now = nowSec()
    if session.expiresAt and now >= session.expiresAt then
        local cd = stopSession(src, 'expired')
        return { active = false, expired = true, cooldown = cd }
    end

    if not Bridge.isAuthorizedK9(src) then
        local cd = stopSession(src, 'revoked')
        return { active = false, cooldown = cd }
    end

    if Config.ScentMode.RequireK9Ped and not isK9PedServer(src) then
        local cd = stopSession(src, 'left_ped')
        return { active = false, cooldown = cd }
    end

    local k9Ped = GetPlayerPed(src)
    if not k9Ped or k9Ped == 0 or not DoesEntityExist(k9Ped) then
        return { active = false }
    end

    local k9Coords = GetEntityCoords(k9Ped)
    local k9Bucket = GetPlayerRoutingBucket(src)
    local ownedSkills, skillData = resolveSkillProfile(src)
    local activeSkills = resolveActiveScanSkills(ownedSkills, type(payload) == 'table' and payload.focus or nil)
    local rangeBonus = maxRangeBonusForSkills(activeSkills, skillData)

    -- The server's weather sync is the truth; the client's word is only a fallback.
    local synced = GlobalState.weather
    local weatherName = type(synced) == 'table' and type(synced.weather) == 'string' and synced.weather
        or type(payload) == 'table' and type(payload.weather) == 'string' and payload.weather or nil
    local isIndoors = type(payload) == 'table' and payload.indoors == true
    local wMods = BlueK9Logic.getWeatherModifiers(weatherName, Config.Weather, isIndoors)

    local includeContainers = Config.ScentMode.ScanContainers == true
    local maxCats = tonumber(Config.Vfx.MaxCategoriesPerTarget) or 3
    local detectionXp = Config.Progression and Config.Progression.FieldXp and tonumber(Config.Progression.FieldXp.DetectionXp) or 0

    local resultPlayers = {}
    local resultVehicles = {}
    local resultDrops = {}
    local resultTrails = {}

    if #activeSkills > 0 and type(payload) == 'table' then
        -- 1. Scan nearby players
        if Config.ScentMode.ScanPlayers and type(payload.players) == 'table' then
            local maxRange = ((tonumber(Config.ScentMode.PlayerRange) or 18.0) * wMods.rangeMult) + rangeBonus + 3.0
            local seenPlayers = {}
            local limit = math.min(#payload.players, 32)

            for i = 1, limit do
                local targetSrc = tonumber(payload.players[i])
                if targetSrc and targetSrc ~= src and not seenPlayers[targetSrc] then
                    seenPlayers[targetSrc] = true
                    local targetPed = GetPlayerPed(targetSrc)
                    if targetPed and targetPed ~= 0 and DoesEntityExist(targetPed)
                        and GetPlayerRoutingBucket(targetSrc) == k9Bucket
                    then
                        local targetCoords = GetEntityCoords(targetPed)
                        if dist3(k9Coords, targetCoords) <= maxRange then
                            local hits = evaluatePlayerTarget(targetSrc, activeSkills, wMods.scentMult, maxCats, skillData, includeContainers)
                            if #hits > 0 then
                                resultPlayers[#resultPlayers + 1] = {
                                    src = targetSrc,
                                    hits = hits,
                                }
                                if detectionXp > 0 then
                                    for h = 1, #hits do
                                        awardFieldXp(src, hits[h].id, 'p:' .. tostring(targetSrc), detectionXp)
                                    end
                                end
                            end
                        end
                    end
                end
            end
        end

        -- 2. Scan nearby vehicles (trunk, glovebox, occupants)
        if Config.ScentMode.ScanVehicles and type(payload.vehicles) == 'table' then
            local vehCfg = Config.ScentMode.Vehicles or {}
            local maxRange = ((tonumber(Config.ScentMode.VehicleRange) or 16.0) * wMods.rangeMult) + rangeBonus + 4.0
            local maxPerScan = tonumber(vehCfg.MaxPerScan) or 12
            local closedMult = tonumber(vehCfg.ClosedMultiplier) or 0.7
            local seenVehs = {}
            local limit = math.min(#payload.vehicles, maxPerScan)

            for i = 1, limit do
                local entry = payload.vehicles[i]
                local netId = type(entry) == 'table' and tonumber(entry.netId) or tonumber(entry)
                local isOpen = type(entry) == 'table' and entry.open == true
                local occupantSrcs = type(entry) == 'table' and type(entry.occupants) == 'table' and entry.occupants or nil

                if netId and netId > 0 and not seenVehs[netId] then
                    seenVehs[netId] = true
                    local veh = NetworkGetEntityFromNetworkId(netId)
                    if veh and veh ~= 0 and DoesEntityExist(veh)
                        and GetEntityType(veh) == 2
                        and GetEntityRoutingBucket(veh) == k9Bucket
                    then
                        local vehCoords = GetEntityCoords(veh)
                        if dist3(k9Coords, vehCoords) <= maxRange then
                            local plate = GetVehicleNumberPlateText(veh)
                            local cleanPlate = trimPlate(plate)
                            local trunkItems, gloveItems = Bridge.getVehicleItems(
                                plate,
                                netId,
                                vehCfg.ScanTrunk ~= false,
                                vehCfg.ScanGlovebox ~= false,
                                includeContainers
                            )

                            local trunkRes, cabinRes = nil, nil
                            if cleanPlate ~= '' and K9Residual and Config.ResidualScent and Config.ResidualScent.Enabled and Config.ResidualScent.TrackVehicles then
                                local vtKey = 'vt:' .. cleanPlate
                                local vcKey = 'vc:' .. cleanPlate
                                if vehCfg.ScanTrunk ~= false then
                                    if #allContrabandSkills > 0 then
                                        local rawTrunk = BlueK9Logic.scoreInventoryRaw(trunkItems, allContrabandSkills, Config.ScentCategories, 1.0, Config.Masking)
                                        K9Residual.observe(vtKey, rawTrunk)
                                    end
                                    trunkRes = K9Residual.getActiveScores(vtKey)
                                end
                                if vehCfg.ScanGlovebox ~= false then
                                    if #allContrabandSkills > 0 then
                                        local rawGlove = BlueK9Logic.scoreInventoryRaw(gloveItems, allContrabandSkills, Config.ScentCategories, 1.0, Config.Masking)
                                        K9Residual.observe(vcKey, rawGlove)
                                    end
                                    cabinRes = K9Residual.getActiveScores(vcKey)
                                end
                            end

                            local storageMult = (isOpen and 1.0 or closedMult) * wMods.scentMult
                            local trunkHits = BlueK9Logic.evaluateInventory(trunkItems, activeSkills, Config.ScentCategories, storageMult, maxCats, skillData, Config.Progression, Config.Masking, trunkRes)
                            local gloveHits = BlueK9Logic.evaluateInventory(gloveItems, activeSkills, Config.ScentCategories, storageMult, maxCats, skillData, Config.Progression, Config.Masking, cabinRes)

                            local cabinHitLists = {}
                            if #gloveHits > 0 then
                                cabinHitLists[#cabinHitLists + 1] = gloveHits
                            end

                            if vehCfg.ScanOccupants ~= false and occupantSrcs then
                                for j = 1, math.min(#occupantSrcs, 8) do
                                    local occSrc = tonumber(occupantSrcs[j])
                                    if occSrc and occSrc ~= src then
                                        local occPed = GetPlayerPed(occSrc)
                                        if occPed and occPed ~= 0 and GetVehiclePedIsIn(occPed, false) == veh then
                                            local occHits = evaluatePlayerTarget(occSrc, activeSkills, storageMult, maxCats, skillData, includeContainers)
                                            if #occHits > 0 then
                                                cabinHitLists[#cabinHitLists + 1] = occHits
                                            end
                                        end
                                    end
                                end
                            end

                            local cabinHits = BlueK9Logic.mergeHits(cabinHitLists, maxCats)

                            if #trunkHits > 0 or #cabinHits > 0 then
                                resultVehicles[#resultVehicles + 1] = {
                                    netId = netId,
                                    trunkHits = trunkHits,
                                    cabinHits = cabinHits,
                                }
                                if detectionXp > 0 then
                                    local combined = BlueK9Logic.mergeHits({ trunkHits, cabinHits }, maxCats)
                                    for h = 1, #combined do
                                        awardFieldXp(src, combined[h].id, 'v:' .. tostring(netId), detectionXp)
                                    end
                                end
                            end
                        end
                    end
                end
            end
        end

        -- 3. Scan ox_inventory drops and placed training aids.
        if Config.ScentMode.ScanDrops then
            local maxRange = ((tonumber(Config.ScentMode.DropRange) or 18.0) * wMods.rangeMult) + rangeBonus + 3.0
            local function scanDrop(id, coords, items, xpKey)
                local hits = BlueK9Logic.evaluateInventory(items, activeSkills, Config.ScentCategories, wMods.scentMult, maxCats, skillData, Config.Progression, Config.Masking)
                if #hits == 0 then return end
                resultDrops[#resultDrops + 1] = { id = id, x = coords.x, y = coords.y, z = coords.z, hits = hits }
                if detectionXp > 0 then
                    for h = 1, #hits do awardFieldXp(src, hits[h].id, xpKey, detectionXp) end
                end
            end

            for _, aid in ipairs(K9TrainingProps.nearby(k9Bucket, k9Coords, maxRange)) do
                -- Replacing the same type of training aid keeps the same Field XP cooldown.
                scanDrop(aid.id, aid.coords, {{ name = aid.item, count = 1 }}, 'training:' .. aid.item)
            end
            local seenDrops = {}
            local limit = type(payload.drops) == 'table' and math.min(#payload.drops, 24) or 0

            for i = 1, limit do
                local dropId = payload.drops[i]
                if type(dropId) == 'string' and not seenDrops[dropId] then
                    seenDrops[dropId] = true
                    local coords, items = Bridge.getDropItems(dropId, includeContainers)
                    if coords and items and dist3(k9Coords, coords) <= maxRange then
                        scanDrop(dropId, coords, items, 'd:' .. dropId)
                    end
                end
            end
        end

        -- 4. Human Scent Tracking breadcrumbs
        if Config.Tracking.Enabled then
            local canTrack = (not Config.Tracking.RequireSkill) or BlueK9Logic.hasSkill(activeSkills, 'tracking')
            if canTrack then
                local locked = lockedTracks[src]
                local trackProg = BlueK9Logic.getSkillProgress(skillData.tracking, Config.Progression)
                local trackBonus = (trackProg.unlocked and trackProg.rangeBonus) or 0.0
                local rankLifeMult = (trackProg.unlocked and trackProg.trailLifetimeMult) or 1.0
                local effectiveLifeMult = (tonumber(wMods.trailLifetimeMult) or 1.0) * rankLifeMult
                resultTrails = K9Tracking.getBreadcrumbsForScan(src, locked and locked.identifier or nil, trackBonus, effectiveLifeMult)
            end
        end
    end

    -- Per-category rank multipliers so Novice K9s see smaller/fainter wisps and Master K9s see bold plumes
    local skillScales = {}
    local skillAlphas = {}
    for i = 1, #activeSkills do
        local catId = activeSkills[i]
        local prog = BlueK9Logic.getSkillProgress(skillData[catId], Config.Progression)
        if prog.unlocked then
            skillScales[catId] = prog.scaleMult
            skillAlphas[catId] = prog.alphaMult
        end
    end

    local remaining = session.expiresAt and math.max(0, session.expiresAt - now) or 0
    return {
        active = true,
        remaining = remaining,
        rangeBonus = rangeBonus,
        rangeMult = wMods.rangeMult,
        skillScales = skillScales,
        skillAlphas = skillAlphas,
        players = resultPlayers,
        vehicles = resultVehicles,
        drops = resultDrops,
        trails = resultTrails,
    }
end

---Authoritative scent scan invoked periodically by the client while Scent Mode is active.
---The client scans every ScanIntervalMs; a request much sooner gets the last answer again instead of a new scan.
lib.callback.register('blue_k9:server:scan', function(src, payload)
    local nowMs = GetGameTimer()
    local minGap = math.max(400, (tonumber(Config.ScentMode.ScanIntervalMs) or 1500) * 0.5)
    local last = lastScan[src]
    if last and sessions[src] and nowMs - last.at < minGap then return last.result end

    -- Noted before the scan: it waits for the database, and a request in the meantime must not start another one.
    last = { at = nowMs, result = last and last.result or { active = true } }
    lastScan[src] = last
    last.result = scan(src, payload)
    return last.result
end)

-- =============================================================================
-- Physical Training Aid Imprinting Drills & Skill Management
-- (Requires physically standing next to a placed training pouch or scent rag)
-- =============================================================================

local function resolveAidCategory(aid)
    if type(aid) ~= 'table' then return nil end
    if aid.kind == 'scent_rag' then
        return 'tracking'
    end
    local map = Config.TrainingProps and Config.TrainingProps.ItemCategories
    return type(map) == 'table' and map[aid.item] or nil
end

local function validatePhysicalAid(src, aidId)
    if not K9TrainingProps or not K9TrainingProps.get then
        return nil, 'no_training_aid'
    end
    local aid = K9TrainingProps.get(aidId)
    if not aid then
        return nil, 'no_training_aid'
    end
    local ped = GetPlayerPed(src)
    if not ped or ped == 0 or not DoesEntityExist(ped) then
        return nil, 'invalid_ped'
    end
    if aid.bucket ~= GetPlayerRoutingBucket(src) or dist3(GetEntityCoords(ped), aid.coords) > 3.2 then
        return nil, 'too_far'
    end
    local catId = resolveAidCategory(aid)
    if not catId then
        return nil, 'invalid_category'
    end
    return catId
end

local function validateDrillRequest(src, catId)
    if not Bridge.isAuthorizedK9(src) then
        return false, 'not_authorized'
    end

    local cat = type(catId) == 'string' and Config.ScentCategories[catId] or nil
    if type(cat) ~= 'table' or cat.enabled == false then
        return false, 'invalid_category'
    end

    local trainCfg = Config.Progression and Config.Progression.Training or {}
    if trainCfg.RequireK9Ped and not isK9PedServer(src) then
        return false, 'not_k9_ped'
    end

    if not isInTrainingZone(src) then
        return false, 'outside_training_zone'
    end

    local now = nowSec()
    if drillCooldowns[src] and drillCooldowns[src] > now then
        return false, 'drill_cooldown', math.ceil(drillCooldowns[src] - now)
    end

    local mode = Config.Skills.Mode or 'learn'
    local unlockedSkills, skillData = resolveSkillProfile(src)
    local entry = skillData[catId]
    local isUnlocked = type(entry) == 'table' and entry.unlocked == true

    if not isUnlocked then
        if mode ~= 'learn' and mode ~= 'both' then
            return false, 'learning_disabled'
        end
        local limit = tonumber(Config.Skills.MaxSkills) or 0
        if limit > 0 and #unlockedSkills >= limit then
            return false, 'max_skills_reached'
        end
    else
        if not Config.Progression or not Config.Progression.Enabled then
            return false, 'progression_disabled'
        end
        local prog = BlueK9Logic.getSkillProgress(entry, Config.Progression)
        if prog.level >= prog.maxLevel then
            return false, 'max_level'
        end
        local maxDrill = tonumber(trainCfg.MaxDrillLevel)
        if maxDrill ~= nil and prog.level >= maxDrill then
            return false, 'drill_cap_reached'
        end
    end

    return true
end

lib.callback.register('blue_k9:server:startDrill', function(src, aidId)
    local catId, aidReason = validatePhysicalAid(src, aidId)
    if not catId then
        return { ok = false, reason = aidReason }
    end
    local ok, reason, cd = validateDrillRequest(src, catId)
    if not ok then
        return { ok = false, reason = reason, cooldown = cd }
    end

    activeDrills[src] = {
        aidId = aidId,
        catId = catId,
        startedAt = nowSec(),
    }

    return { ok = true, catId = catId }
end)

lib.callback.register('blue_k9:server:completeDrill', function(src, aidId, passed)
    local pending = activeDrills[src]
    activeDrills[src] = nil

    if not passed then
        return { ok = false, reason = 'drill_failed' }
    end

    if not pending or pending.aidId ~= aidId then
        return { ok = false, reason = 'no_active_drill' }
    end

    local catId, aidReason = validatePhysicalAid(src, aidId)
    if not catId or catId ~= pending.catId then
        return { ok = false, reason = aidReason or 'no_training_aid' }
    end

    local ok, reason, cd = validateDrillRequest(src, catId)
    if not ok then
        return { ok = false, reason = reason, cooldown = cd }
    end

    -- Verify minimum elapsed time so clients cannot spam completeDrill instantaneously
    local trainCfg = Config.Progression and Config.Progression.Training or {}
    local minSec = math.max(0.5, ((tonumber(trainCfg.DrillDurationMs) or 5000) / 1000.0) * 0.65)
    if (nowSec() - pending.startedAt) < minSec then
        return { ok = false, reason = 'drill_too_fast' }
    end

    local identifier = Bridge.getIdentifier(src)
    if not identifier then return { ok = false, reason = 'no_identifier' } end

    local _, currentData = resolveSkillProfile(src)
    local dataCopy = cloneSkillData(currentData)
    local xpGain = tonumber(trainCfg.XpPerDrill) or 25

    local res = BlueK9Logic.applySkillXp(dataCopy, catId, xpGain, true, Config.Progression, Config.ScentCategories, Config.Skills.MaxSkills)
    if not res.ok then
        return { ok = false, reason = res.reason }
    end

    local drillCd = tonumber(trainCfg.DrillCooldownSeconds) or 12
    if drillCd > 0 then
        drillCooldowns[src] = nowSec() + drillCd
    end

    local skills, skillData = saveOwnProgress(src, identifier, dataCopy, 'training_drill')

    return {
        ok = true,
        xpGain = xpGain,
        unlockedNow = res.unlockedNow == true,
        leveledUp = res.leveledUp == true,
        level = res.level,
        skills = skills,
        skillData = skillData,
        cooldown = drillCd,
    }
end)

lib.callback.register('blue_k9:server:forgetSkill', function(src, catId)
    if not Config.Skills.AllowForgetSkill then
        return { ok = false, reason = 'forget_disabled' }
    end
    if not Bridge.isAuthorizedK9(src) then
        return { ok = false, reason = 'not_authorized' }
    end
    if type(catId) ~= 'string' or not Config.ScentCategories[catId] then
        return { ok = false, reason = 'invalid_category' }
    end

    local identifier = Bridge.getIdentifier(src)
    if not identifier then return { ok = false, reason = 'no_identifier' } end

    local _, currentData = resolveSkillProfile(src)
    local dataCopy = cloneSkillData(currentData)
    dataCopy[catId] = nil

    local skills, skillData = saveOwnProgress(src, identifier, dataCopy, Bridge.getPlayerName(src))

    return {
        ok = true,
        skills = skills,
        skillData = skillData,
    }
end)

---Self-select skills directly (only when Config.Skills.Mode == 'self' or 'both').
lib.callback.register('blue_k9:server:setSelfSkills', function(src, skills)
    local mode = Config.Skills.Mode or 'learn'
    if mode ~= 'self' and mode ~= 'both' then
        return { ok = false, reason = 'self_select_disabled' }
    end
    if not Bridge.isAuthorizedK9(src) then
        return { ok = false, reason = 'not_authorized' }
    end

    local identifier = Bridge.getIdentifier(src)
    if not identifier then
        return { ok = false, reason = 'no_identifier' }
    end

    local _, existingData = resolveSkillProfile(src)
    local profile = K9DB.save(identifier, {
        characterName = Bridge.getPlayerName(src),
        skillData = pickSkills(existingData, skills),
        updatedBy = Bridge.getPlayerName(src),
    })

    return { ok = true, skills = profile.skills, skillData = profile.skillData }
end)

-- =============================================================================
-- Supervisor / Admin Certification Callbacks (/k9cert)
-- =============================================================================

lib.callback.register('blue_k9:server:supervisorOverview', function(src)
    if not Bridge.isSupervisor(src) then
        return { ok = false }
    end

    local online = {}
    local players = GetPlayers()
    for i = 1, #players do
        local pSrc = tonumber(players[i])
        if pSrc then
            local id = Bridge.getIdentifier(pSrc)
            local profile = id and K9DB.get(id) or nil
            online[#online + 1] = {
                src = pSrc,
                identifier = id,
                name = Bridge.getPlayerName(pSrc),
                authorized = Bridge.isAuthorizedK9(pSrc, false),
                skills = profile and profile.skills or {},
                skillData = profile and profile.skillData or {},
                notes = profile and profile.notes or nil,
            }
        end
    end

    table.sort(online, function(a, b)
        if a.authorized ~= b.authorized then
            return a.authorized
        end
        return a.name:lower() < b.name:lower()
    end)

    return {
        ok = true,
        online = online,
        profiles = K9DB.getAll(),
    }
end)

lib.callback.register('blue_k9:server:certifyProfile', function(src, targetData)
    if not Bridge.isSupervisor(src) then
        return { ok = false, reason = 'not_supervisor' }
    end
    if type(targetData) ~= 'table' or type(targetData.identifier) ~= 'string' or targetData.identifier == ''
        or #targetData.identifier > 64 then
        return { ok = false, reason = 'invalid_identifier' }
    end

    local identifier = targetData.identifier
    local characterName = (type(targetData.characterName) == 'string' and targetData.characterName ~= ''
        and targetData.characterName or identifier):sub(1, 128)
    local notes = type(targetData.notes) == 'string' and targetData.notes:sub(1, 255) or nil

    local existing = K9DB.get(identifier)

    -- Preserve existing XP on kept skills, or apply optional grantLevel from supervisor
    local grantLevel = tonumber(targetData.grantLevel)
    local grantXp = nil
    if grantLevel and Config.Progression and Config.Progression.Levels and Config.Progression.Levels[grantLevel] then
        grantXp = tonumber(Config.Progression.Levels[grantLevel].xpRequired) or 0
    end

    local profile = K9DB.save(identifier, {
        characterName = characterName,
        skillData = pickSkills(existing and existing.skillData or {}, targetData.skills, grantXp),
        notes = notes,
        updatedBy = Bridge.getPlayerName(src),
    })

    local players = GetPlayers()
    for i = 1, #players do
        local pSrc = tonumber(players[i])
        if pSrc and Bridge.getIdentifier(pSrc) == identifier then
            TriggerClientEvent('blue_k9:client:skillsUpdated', pSrc, resolveSkillProfile(pSrc))
            break
        end
    end

    return { ok = true, profile = profile }
end)

lib.callback.register('blue_k9:server:deleteProfile', function(src, identifier)
    if not Bridge.isSupervisor(src) then
        return { ok = false, reason = 'not_supervisor' }
    end
    if type(identifier) ~= 'string' or identifier == '' or #identifier > 64 then
        return { ok = false, reason = 'invalid_identifier' }
    end

    K9DB.delete(identifier)

    local players = GetPlayers()
    for i = 1, #players do
        local pSrc = tonumber(players[i])
        if pSrc and Bridge.getIdentifier(pSrc) == identifier then
            local skills, skillData = resolveSkillProfile(pSrc)
            TriggerClientEvent('blue_k9:client:skillsUpdated', pSrc, skills, skillData)
            break
        end
    end

    return { ok = true }
end)

-- =============================================================================
-- Tracking Lock Callbacks
-- =============================================================================

local function canPlayerTrack(src)
    if not Config.Tracking.Enabled then return false, 'tracking_disabled' end
    if not Bridge.isAuthorizedK9(src) then return false, 'not_authorized' end
    if Config.ScentMode.RequireK9Ped and not isK9PedServer(src) then return false, 'not_k9_ped' end
    if Config.Tracking.RequireSkill then
        local skills = resolveSkillProfile(src)
        if not BlueK9Logic.hasSkill(skills, 'tracking') then
            return false, 'no_tracking_skill'
        end
    end
    return true
end

lib.callback.register('blue_k9:server:lockTrack', function(src, req)
    local ok, reason = canPlayerTrack(src)
    if not ok then
        return { ok = false, reason = reason }
    end

    local k9Ped = GetPlayerPed(src)
    if not k9Ped or k9Ped == 0 then return { ok = false, reason = 'invalid_ped' } end
    local k9Coords = GetEntityCoords(k9Ped)
    local k9Bucket = GetPlayerRoutingBucket(src)
    local lockDist = (tonumber(Config.Tracking.LockDistance) or 8.0) + 2.0
    local trackXp = Config.Progression and Config.Progression.FieldXp and tonumber(Config.Progression.FieldXp.TrackLockXp) or 0

    local kind = type(req) == 'table' and req.kind or 'nearest'

    if kind == 'player' then
        local targetSrc = tonumber(req.targetSrc)
        if not targetSrc or targetSrc == src then
            return { ok = false, reason = 'invalid_target' }
        end
        local targetPed = GetPlayerPed(targetSrc)
        if not targetPed or targetPed == 0 or not DoesEntityExist(targetPed)
            or GetPlayerRoutingBucket(targetSrc) ~= k9Bucket
        then
            return { ok = false, reason = 'target_unavailable' }
        end
        if dist3(k9Coords, GetEntityCoords(targetPed)) > lockDist then
            return { ok = false, reason = 'too_far' }
        end

        local targetId = Bridge.getIdentifier(targetSrc)
        if not targetId then return { ok = false, reason = 'invalid_target' } end

        K9Tracking.touchPlayer(targetSrc)
        lockedTracks[src] = { identifier = targetId, label = 'Suspect Scent' }
        if trackXp > 0 then
            awardFieldXp(src, 'tracking', 'tp:' .. targetId, trackXp)
        end
        return { ok = true, lockedTrack = lockedTracks[src] }
    elseif kind == 'vehicle' then
        local netId = tonumber(req.netId)
        if not netId or netId <= 0 then
            return { ok = false, reason = 'invalid_target' }
        end
        local veh = NetworkGetEntityFromNetworkId(netId)
        if not veh or veh == 0 or not DoesEntityExist(veh) or GetEntityRoutingBucket(veh) ~= k9Bucket then
            return { ok = false, reason = 'target_unavailable' }
        end
        if dist3(k9Coords, GetEntityCoords(veh)) > (lockDist + 3.0) then
            return { ok = false, reason = 'too_far' }
        end

        local driverId = K9Tracking.getVehicleLastDriver(netId)
        if not driverId or driverId == Bridge.getIdentifier(src) then
            return { ok = false, reason = 'no_scent_found' }
        end

        lockedTracks[src] = { identifier = driverId, label = 'Vehicle Driver Scent' }
        if trackXp > 0 then
            awardFieldXp(src, 'tracking', 'tv:' .. driverId, trackXp)
        end
        return { ok = true, lockedTrack = lockedTracks[src] }
    elseif kind == 'rag' then
        local ragId = type(req.ragId) == 'string' and req.ragId or nil
        local aid = ragId and K9TrainingProps and K9TrainingProps.get and K9TrainingProps.get(ragId) or nil
        if not aid or aid.kind ~= 'scent_rag' or aid.bucket ~= k9Bucket then
            return { ok = false, reason = 'no_scent_found' }
        end
        if dist3(k9Coords, aid.coords) > lockDist then
            return { ok = false, reason = 'too_far' }
        end
        if not K9Tracking.hasRagTrail(ragId) then
            return { ok = false, reason = 'no_scent_found' }
        end
        local ragTrailId = K9Tracking.ragIdentifier(ragId)
        lockedTracks[src] = { identifier = ragTrailId, label = 'Scent Rag Trail' }
        if trackXp > 0 then
            awardFieldXp(src, 'tracking', 'rag:' .. ragId, trackXp)
        end
        return { ok = true, lockedTrack = lockedTracks[src] }
    else
        -- Default: sniff nearest suspect or ground breadcrumb within LockDistance
        local bestPlayerSrc, bestPlayerDist = nil, lockDist
        local players = GetPlayers()
        for i = 1, #players do
            local pSrc = tonumber(players[i])
            if pSrc and pSrc ~= src and GetPlayerRoutingBucket(pSrc) == k9Bucket then
                local ignore = Config.Tracking.IgnoreLeoTrails and Bridge.isOnDutyLeo(pSrc)
                if not ignore then
                    local ped = GetPlayerPed(pSrc)
                    if ped and ped ~= 0 and DoesEntityExist(ped) then
                        local d = dist3(k9Coords, GetEntityCoords(ped))
                        if d < bestPlayerDist then
                            bestPlayerDist = d
                            bestPlayerSrc = pSrc
                        end
                    end
                end
            end
        end

        if bestPlayerSrc then
            local targetId = Bridge.getIdentifier(bestPlayerSrc)
            if targetId then
                K9Tracking.touchPlayer(bestPlayerSrc)
                lockedTracks[src] = { identifier = targetId, label = 'Suspect Scent' }
                if trackXp > 0 then
                    awardFieldXp(src, 'tracking', 'tp:' .. targetId, trackXp)
                end
                return { ok = true, lockedTrack = lockedTracks[src] }
            end
        end

        local nearestTrail = K9Tracking.findNearestTrail(src, lockDist)
        if nearestTrail then
            local isTraining = K9Tracking.isTrainingTrail(nearestTrail.identifier)
            lockedTracks[src] = {
                identifier = nearestTrail.identifier,
                label = nearestTrail.label or (isTraining and 'Scent Rag Trail' or 'Ground Trail'),
            }
            if trackXp > 0 then
                awardFieldXp(src, 'tracking', 'tt:' .. nearestTrail.identifier, trackXp)
            end
            return { ok = true, lockedTrack = lockedTracks[src] }
        end

        return { ok = false, reason = 'no_scent_found' }
    end
end)

lib.callback.register('blue_k9:server:clearTrack', function(src)
    lockedTracks[src] = nil
    return { ok = true }
end)

-- =============================================================================
-- Handler <-> K9 RP Interaction Callbacks (Pet/Praise & Cruiser Assist)
-- =============================================================================

lib.callback.register('blue_k9:server:praiseK9', function(src, targetSrc)
    local hCfg = Config.Handler
    if not hCfg or not hCfg.Enabled then
        return { ok = false, reason = 'handler_disabled' }
    end
    if not Bridge.isOnDutyLeo(src) then
        return { ok = false, reason = 'not_authorized' }
    end
    local k9Src = tonumber(targetSrc)
    if not k9Src or k9Src == src or not isK9PedServer(k9Src) or not Bridge.isAuthorizedK9(k9Src) then
        return { ok = false, reason = 'invalid_target' }
    end
    local hPed = GetPlayerPed(src)
    local k9Ped = GetPlayerPed(k9Src)
    if not hPed or hPed == 0 or not k9Ped or k9Ped == 0
        or GetPlayerRoutingBucket(src) ~= GetPlayerRoutingBucket(k9Src)
        or dist3(GetEntityCoords(hPed), GetEntityCoords(k9Ped)) > 4.0
    then
        return { ok = false, reason = 'too_far' }
    end

    local now = nowSec()
    local reduced = 0
    if not praiseCooldowns[k9Src] or praiseCooldowns[k9Src] <= now then
        local cdSec = tonumber(hCfg.PraiseCooldownSeconds) or 30
        praiseCooldowns[k9Src] = now + cdSec
        local shave = tonumber(hCfg.PraiseCooldownReductionSeconds) or 8
        if shave > 0 and cooldowns[k9Src] and cooldowns[k9Src] > now then
            local newReady = math.max(now, cooldowns[k9Src] - shave)
            reduced = math.ceil(cooldowns[k9Src] - newReady)
            cooldowns[k9Src] = newReady > now and newReady or nil
        end
    end

    TriggerClientEvent('blue_k9:client:praised', k9Src, Bridge.getPlayerName(src), reduced)
    return { ok = true, reduced = reduced }
end)

lib.callback.register('blue_k9:server:handlerVehicleK9', function(src, targetSrc, vehNetId, action)
    local hCfg = Config.Handler
    if not hCfg or not hCfg.Enabled or hCfg.AllowVehicleAssist == false then
        return { ok = false, reason = 'handler_disabled' }
    end
    if not Bridge.isOnDutyLeo(src) then
        return { ok = false, reason = 'not_authorized' }
    end
    local k9Src = tonumber(targetSrc)
    if not k9Src or k9Src == src or not isK9PedServer(k9Src) or not Bridge.isAuthorizedK9(k9Src) then
        return { ok = false, reason = 'invalid_target' }
    end
    local hPed = GetPlayerPed(src)
    local k9Ped = GetPlayerPed(k9Src)
    if not hPed or hPed == 0 or not k9Ped or k9Ped == 0
        or GetPlayerRoutingBucket(src) ~= GetPlayerRoutingBucket(k9Src)
        or dist3(GetEntityCoords(hPed), GetEntityCoords(k9Ped)) > 6.0
    then
        return { ok = false, reason = 'too_far' }
    end

    local netId = tonumber(vehNetId) or 0
    if action == 'enter' then
        local veh = netId > 0 and NetworkGetEntityFromNetworkId(netId) or 0
        if not veh or veh == 0 or not DoesEntityExist(veh) or dist3(GetEntityCoords(hPed), GetEntityCoords(veh)) > 6.0 then
            return { ok = false, reason = 'invalid_target' }
        end
    end

    TriggerClientEvent('blue_k9:client:handlerVehicle', k9Src, netId, action == 'exit' and 'exit' or 'enter')
    return { ok = true }
end)

-- =============================================================================
-- K9 Apprehension / Leg-Latch Callback
-- =============================================================================

lib.callback.register('blue_k9:server:apprehend', function(src, targetSrc)
    local appCfg = Config.Apprehension
    if not appCfg or not appCfg.Enabled then
        return { ok = false, reason = 'apprehension_disabled' }
    end

    if not Bridge.isAuthorizedK9(src) then
        return { ok = false, reason = 'not_authorized' }
    end

    if appCfg.RequireK9Ped and not isK9PedServer(src) then
        return { ok = false, reason = 'not_k9_ped' }
    end

    -- Down or dead: the K9 menu still opens then, and qbx_medical sets isDead up to a second after the health is 0.
    if Player(src).state.isDead or GetEntityHealth(GetPlayerPed(src)) <= 0 then
        return { ok = false, reason = 'k9_down' }
    end

    local skills, skillData = resolveSkillProfile(src)
    if appCfg.RequireSkill and not BlueK9Logic.hasSkill(skills, 'apprehension') then
        return { ok = false, reason = 'no_apprehension_skill' }
    end

    local now = nowSec()
    if apprehensionCooldowns[src] and apprehensionCooldowns[src] > now then
        return {
            ok = false,
            reason = 'cooldown',
            cooldown = math.ceil(apprehensionCooldowns[src] - now),
        }
    end

    targetSrc = tonumber(targetSrc)
    if not targetSrc or targetSrc <= 0 or targetSrc == src then
        return { ok = false, reason = 'invalid_target' }
    end

    local k9Ped = GetPlayerPed(src)
    if not k9Ped or k9Ped == 0 or not DoesEntityExist(k9Ped) then
        return { ok = false, reason = 'invalid_ped' }
    end

    local targetPed = GetPlayerPed(targetSrc)
    if not targetPed or targetPed == 0 or not DoesEntityExist(targetPed) then
        return { ok = false, reason = 'target_unavailable' }
    end

    if GetPlayerRoutingBucket(targetSrc) ~= GetPlayerRoutingBucket(src) then
        return { ok = false, reason = 'target_unavailable' }
    end

    if GetVehiclePedIsIn(targetPed, false) ~= 0 then
        return { ok = false, reason = 'target_in_vehicle' }
    end

    local maxDist = (tonumber(appCfg.MaxRange) or 2.8) + 1.5
    if dist3(GetEntityCoords(k9Ped), GetEntityCoords(targetPed)) > maxDist then
        return { ok = false, reason = 'too_far' }
    end

    if appCfg.IgnoreLeoTargets and Bridge.isOnDutyLeo(targetSrc) then
        return { ok = false, reason = 'target_leo' }
    end

    if apprehensionImmunity[targetSrc] and apprehensionImmunity[targetSrc] > now then
        return { ok = false, reason = 'target_immune' }
    end

    local prog = BlueK9Logic.getSkillProgress(skillData.apprehension, Config.Progression)
    local params = BlueK9Logic.computeApprehensionParams(prog.level, appCfg)

    apprehensionCooldowns[src] = now + params.cooldown
    local immunitySec = tonumber(appCfg.TargetImmunitySeconds) or 12
    if immunitySec > 0 then
        apprehensionImmunity[targetSrc] = now + immunitySec
    end

    TriggerClientEvent('blue_k9:client:latched', targetSrc, params)

    local appXp = tonumber(appCfg.FieldXp) or 0
    if appXp > 0 then
        awardFieldXp(src, 'apprehension', 'ap:' .. tostring(targetSrc), appXp)
    end

    return { ok = true, cooldown = params.cooldown }
end)

AddEventHandler('playerDropped', function()
    local src = source
    sessions[src] = nil
    cooldowns[src] = nil
    drillCooldowns[src] = nil
    activeDrills[src] = nil
    fieldXpLock[src] = nil
    lockedTracks[src] = nil
    praiseCooldowns[src] = nil
    lastScan[src] = nil
    apprehensionCooldowns[src] = nil
    apprehensionImmunity[src] = nil
end)

-- =============================================================================
-- Server Exports (for third-party integration)
-- =============================================================================

exports('GetSkills', function(srcOrIdentifier)
    if type(srcOrIdentifier) == 'number' then
        local skills = resolveSkillProfile(srcOrIdentifier)
        return skills
    end
    local profile = K9DB.get(tostring(srcOrIdentifier))
    return profile and profile.skills or {}
end)

exports('GetSkillData', function(srcOrIdentifier)
    if type(srcOrIdentifier) == 'number' then
        local _, data = resolveSkillProfile(srcOrIdentifier)
        return data
    end
    local profile = K9DB.get(tostring(srcOrIdentifier))
    return profile and profile.skillData or {}
end)

exports('HasSkill', function(srcOrIdentifier, skillId)
    local skills
    if type(srcOrIdentifier) == 'number' then
        skills = resolveSkillProfile(srcOrIdentifier)
    else
        local profile = K9DB.get(tostring(srcOrIdentifier))
        skills = profile and profile.skills or {}
    end
    return BlueK9Logic.hasSkill(skills, skillId)
end)

exports('SetSkills', function(identifier, skills, updatedBy)
    if type(identifier) ~= 'string' or identifier == '' then return false end
    local existing = K9DB.get(identifier)
    K9DB.save(identifier, {
        skillData = type(skills) == 'table' and pickSkills(existing and existing.skillData or {}, skills) or nil,
        updatedBy = updatedBy or 'export',
    })
    local players = GetPlayers()
    for i = 1, #players do
        local pSrc = tonumber(players[i])
        if pSrc and Bridge.getIdentifier(pSrc) == identifier then
            TriggerClientEvent('blue_k9:client:skillsUpdated', pSrc, resolveSkillProfile(pSrc))
            break
        end
    end
    return true
end)

exports('IsScentModeActive', function(src)
    local session = sessions[src]
    if not session then return false end
    if session.expiresAt and nowSec() >= session.expiresAt then
        stopSession(src, 'expired')
        return false
    end
    return true
end)

exports('LockTrack', function(k9Src, targetSrc)
    local targetId = Bridge.getIdentifier(targetSrc)
    if not targetId then return false end
    K9Tracking.touchPlayer(targetSrc)
    lockedTracks[k9Src] = { identifier = targetId, label = 'Suspect Scent' }
    TriggerClientEvent('blue_k9:client:trackUpdated', k9Src, lockedTracks[k9Src])
    return true
end)

exports('RegisterCrimeScene', function(coords, label, suspectSrc, bucket)
    return K9Tracking.registerCrimeScene(coords, label, suspectSrc, bucket)
end)

if Config.VersionCheck ~= false and lib and lib.versionCheck then
    lib.versionCheck('JustBlueDolphin/blue_k9')
end
