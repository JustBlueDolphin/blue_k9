-- Client-local colored smoke PTFX manager for blue_k9.
-- All particles use StartParticleFxLooped* (non-networked) so ONLY the K9 player
-- in active Scent Mode sees the colored scent plumes and tracking wisps.

K9Vfx = {}

-- emitters[key] = {
--   handle = number,
--   kind = 'player' | 'vehicle' | 'drop' | 'trail',
--   entity = number?,
--   coords = vector3?,
--   catId = string,
--   category = table,
--   intensity = number,
--   maxRange = number,
--   scale = number,
--   alpha = number,
-- }
local emitters = {}
local loadedAssets = {}
local generation = 0

local function ensureAsset(asset)
    if loadedAssets[asset] and HasNamedPtfxAssetLoaded(asset) then
        return true
    end
    RequestNamedPtfxAsset(asset)
    local deadline = GetGameTimer() + 2000
    while not HasNamedPtfxAssetLoaded(asset) and GetGameTimer() < deadline do
        Wait(10)
    end
    local ok = HasNamedPtfxAssetLoaded(asset)
    if ok then
        loadedAssets[asset] = true
    end
    return ok
end

local function removeEmitter(key)
    local em = emitters[key]
    if not em then return end
    if em.handle and em.handle ~= 0 then
        StopParticleFxLooped(em.handle, false)
        RemoveParticleFx(em.handle, false)
    end
    emitters[key] = nil
end

function K9Vfx.clearAll()
    generation = generation + 1
    for key in pairs(emitters) do
        removeEmitter(key)
    end
end

local function getCategoryVfxConfig(catId, isTrail)
    local cat = Config.ScentCategories[catId]
    local asset = (cat and cat.ptfx and cat.ptfx.asset)
        or (isTrail and Config.Tracking.PtfxAsset)
        or Config.Vfx.DefaultPtfxAsset
        or 'blue_k9_scent'
    local name = (cat and cat.ptfx and cat.ptfx.name)
        or (isTrail and Config.Tracking.PtfxName)
        or Config.Vfx.DefaultPtfxName
        or 'k9_scent_smoke'
    local color = BlueK9Logic.normalizeColor(cat and cat.color)
    return cat or {}, asset, name, color
end

local function spawnEmitter(spec, scale, alpha, scanGeneration)
    local cat, asset, name, color = getCategoryVfxConfig(spec.catId, spec.kind == 'trail')
    if not ensureAsset(asset) or scanGeneration ~= generation then
        return nil
    end

    UseParticleFxAssetNextCall(asset)
    local handle = 0
    local off = spec.offset or vec3(0.0, 0.0, 0.0)

    if spec.kind == 'player' then
        if not spec.entity or not DoesEntityExist(spec.entity) then return nil end
        local boneIdx = GetPedBoneIndex(spec.entity, Config.Vfx.PlayerBone or 24818)
        if boneIdx and boneIdx ~= -1 then
            handle = StartParticleFxLoopedOnEntityBone(
                name, spec.entity,
                off.x, off.y, off.z,
                0.0, 0.0, 0.0,
                boneIdx,
                scale,
                false, false, false
            )
        else
            handle = StartParticleFxLoopedOnEntity(
                name, spec.entity,
                off.x, off.y, off.z + 0.35,
                0.0, 0.0, 0.0,
                scale,
                false, false, false
            )
        end
    elseif spec.kind == 'vehicle' then
        if not spec.entity or not DoesEntityExist(spec.entity) then return nil end
        handle = StartParticleFxLoopedOnEntity(
            name, spec.entity,
            off.x, off.y, off.z,
            0.0, 0.0, 0.0,
            scale,
            false, false, false
        )
    else
        local c = spec.coords
        if not c then return nil end
        local rotZ = (tonumber(spec.heading) or 0.0) + 0.0
        handle = StartParticleFxLoopedAtCoord(
            name,
            c.x + off.x, c.y + off.y, c.z + off.z,
            0.0, 0.0, rotZ,
            scale,
            false, false, false, false
        )
    end

    if not handle or handle == 0 then
        return nil
    end

    SetParticleFxLoopedColour(handle, color.r + 0.0, color.g + 0.0, color.b + 0.0, false)
    SetParticleFxLoopedAlpha(handle, alpha + 0.0)

    return {
        handle = handle,
        kind = spec.kind,
        entity = spec.entity,
        coords = spec.coords,
        offset = off,
        heading = tonumber(spec.heading) or 0.0,
        catId = spec.catId,
        category = cat,
        intensity = spec.intensity,
        maxRange = spec.maxRange,
        scaleMult = tonumber(spec.scaleMult) or 1.0,
        alphaMult = tonumber(spec.alphaMult) or 1.0,
        scale = scale,
        alpha = alpha,
    }
end

local function getMultiOffset(index)
    local list = Config.Vfx.MultiCategoryOffsets
    if type(list) == 'table' and list[index] then
        return list[index]
    end
    return vec3(0.0, 0.0, 0.12)
end

local function computeVehicleZoneOffset(veh, zone, slotIndex)
    local minDim, maxDim = GetModelDimensions(GetEntityModel(veh))
    local multi = getMultiOffset(slotIndex)
    local zTop = (maxDim and maxDim.z or 1.2) * 0.45

    if zone == 'trunk' then
        local rearY = (minDim and minDim.y or -2.0) * 0.78
        return vec3(multi.x * 0.9, rearY, zTop + multi.z * 0.5)
    end
    -- cabin / glovebox
    return vec3(multi.x * 0.9, 0.15, zTop + 0.15 + multi.z * 0.5)
end

local function canSeeTarget(k9Ped, entity, coords)
    if not Config.ScentMode.RequireLineOfSight then
        return true
    end
    if entity and DoesEntityExist(entity) then
        return HasEntityClearLosToEntity(k9Ped, entity, 17)
    end
    if coords then
        local start = GetEntityCoords(k9Ped) + vec3(0.0, 0.0, 0.4)
        local hit = lib.raycast.fromCoords(start, coords + vec3(0.0, 0.0, 0.3), 17, 0)
        return not hit
    end
    return true
end

---Reconcile active smoke particles with the latest server scan payload.
---@param scan table
---@param rampFactor number 0.0..1.0
function K9Vfx.applyScan(scan, rampFactor)
    if type(scan) ~= 'table' then
        K9Vfx.clearAll()
        return
    end

    local scanGeneration = generation
    local k9Ped = PlayerPedId()
    local k9Coords = GetEntityCoords(k9Ped)
    local desired = {}
    local desiredList = {}

    local function queueSpec(key, spec, priority)
        spec.key = key
        spec.priority = priority
        desired[key] = spec
        desiredList[#desiredList + 1] = spec
    end

    local rangeBonus = tonumber(scan.rangeBonus) or 0.0
    local rangeMult = tonumber(scan.rangeMult) or 1.0

    -- 1. Players
    local playerRange = ((tonumber(Config.ScentMode.PlayerRange) or 18.0) + rangeBonus) * rangeMult
    if type(scan.players) == 'table' then
        for i = 1, #scan.players do
            local p = scan.players[i]
            local playerIdx = GetPlayerFromServerId(p.src)
            if playerIdx ~= -1 then
                local ped = GetPlayerPed(playerIdx)
                if ped and ped ~= 0 and DoesEntityExist(ped) and canSeeTarget(k9Ped, ped, nil) then
                    local dist = #(k9Coords - GetEntityCoords(ped))
                    if dist <= playerRange then
                        for h = 1, #(p.hits or {}) do
                            local hit = p.hits[h]
                            local key = ('p:%d:%s'):format(p.src, hit.id)
                            queueSpec(key, {
                                kind = 'player',
                                entity = ped,
                                catId = hit.id,
                                intensity = hit.intensity,
                                maxRange = playerRange,
                                offset = getMultiOffset(h),
                                dist = dist,
                            }, 100.0 + hit.intensity * 50.0 - dist)
                        end
                    end
                end
            end
        end
    end

    -- 2. Vehicles (trunk + cabin/glovebox/occupants)
    local vehRange = ((tonumber(Config.ScentMode.VehicleRange) or 16.0) + rangeBonus) * rangeMult
    if type(scan.vehicles) == 'table' then
        for i = 1, #scan.vehicles do
            local v = scan.vehicles[i]
            if NetworkDoesNetworkIdExist(v.netId) then
                local veh = NetworkGetEntityFromNetworkId(v.netId)
                if veh and veh ~= 0 and DoesEntityExist(veh) and canSeeTarget(k9Ped, veh, nil) then
                    local dist = #(k9Coords - GetEntityCoords(veh))
                    if dist <= vehRange then
                        for h = 1, #(v.trunkHits or {}) do
                            local hit = v.trunkHits[h]
                            local key = ('vt:%d:%s'):format(v.netId, hit.id)
                            queueSpec(key, {
                                kind = 'vehicle',
                                entity = veh,
                                catId = hit.id,
                                intensity = hit.intensity,
                                maxRange = vehRange,
                                offset = computeVehicleZoneOffset(veh, 'trunk', h),
                                dist = dist,
                            }, 90.0 + hit.intensity * 45.0 - dist)
                        end
                        for h = 1, #(v.cabinHits or {}) do
                            local hit = v.cabinHits[h]
                            local key = ('vc:%d:%s'):format(v.netId, hit.id)
                            queueSpec(key, {
                                kind = 'vehicle',
                                entity = veh,
                                catId = hit.id,
                                intensity = hit.intensity,
                                maxRange = vehRange,
                                offset = computeVehicleZoneOffset(veh, 'cabin', h),
                                dist = dist,
                            }, 90.0 + hit.intensity * 45.0 - dist)
                        end
                    end
                end
            end
        end
    end

    -- 3. Ground drops
    local dropRange = ((tonumber(Config.ScentMode.DropRange) or 18.0) + rangeBonus) * rangeMult
    if type(scan.drops) == 'table' then
        for i = 1, #scan.drops do
            local d = scan.drops[i]
            local coords = vec3(d.x, d.y, d.z)
            local dist = #(k9Coords - coords)
            if dist <= dropRange and canSeeTarget(k9Ped, nil, coords) then
                for h = 1, #(d.hits or {}) do
                    local hit = d.hits[h]
                    local key = ('d:%s:%s'):format(tostring(d.id), hit.id)
                    local off = getMultiOffset(h)
                    queueSpec(key, {
                        kind = 'drop',
                        coords = coords,
                        catId = hit.id,
                        intensity = hit.intensity,
                        maxRange = dropRange,
                        offset = vec3(off.x * 0.6, off.y * 0.6, 0.14 + off.z * 0.4),
                        dist = dist,
                    }, 80.0 + hit.intensity * 40.0 - dist)
                end
            end
        end
    end

    -- 4. Tracking breadcrumbs
    local trackRange = ((tonumber(Config.Tracking.TrackViewRange) or 40.0) + rangeBonus) * rangeMult
    if type(scan.trails) == 'table' then
        for i = 1, #scan.trails do
            local pt = scan.trails[i]
            local coords = vec3(pt.x, pt.y, pt.z)
            local dist = #(k9Coords - coords)
            if dist <= trackRange then
                local qx = math.floor(pt.x * 2 + 0.5)
                local qy = math.floor(pt.y * 2 + 0.5)
                local qz = math.floor(pt.z * 2 + 0.5)
                local key = ('t:%d:%d:%d'):format(qx, qy, qz)
                local prio = (pt.locked and 110.0 or 50.0) + (pt.freshness * 30.0) - (dist * 0.5)
                queueSpec(key, {
                    kind = 'trail',
                    coords = coords,
                    heading = tonumber(pt.h) or 0.0,
                    catId = 'tracking',
                    intensity = pt.freshness,
                    maxRange = trackRange,
                    offset = vec3(0.0, 0.0, 0.20),
                    dist = dist,
                }, prio)
            end
        end
    end

    -- Enforce global PTFX pool budget (keep highest-priority specs)
    local maxBudget = tonumber(Config.Vfx.MaxActiveParticles) or 40
    if #desiredList > maxBudget then
        table.sort(desiredList, function(a, b)
            return a.priority > b.priority
        end)
        local kept = {}
        for i = 1, maxBudget do
            kept[desiredList[i].key] = desiredList[i]
        end
        desired = kept
    end

    -- Scent Mode can end while a line-of-sight probe is pending.
    if scanGeneration ~= generation then return end
    -- Remove emitters no longer present
    for key in pairs(emitters) do
        if not desired[key] then
            removeEmitter(key)
        end
    end

    -- Spawn new emitters or update existing ones smoothly
    local fadeFrac = tonumber(Config.Vfx.FadeStartFraction) or 0.65
    local skillScales = type(scan.skillScales) == 'table' and scan.skillScales or nil
    local skillAlphas = type(scan.skillAlphas) == 'table' and scan.skillAlphas or nil
    for key, spec in pairs(desired) do
        if scanGeneration ~= generation then return end
        local distF = BlueK9Logic.distanceFactor(spec.dist, spec.maxRange, fadeFrac)
        local cat = Config.ScentCategories[spec.catId] or {}
        local sMult = (skillScales and tonumber(skillScales[spec.catId])) or 1.0
        local aMult = (skillAlphas and tonumber(skillAlphas[spec.catId])) or 1.0
        spec.scaleMult = sMult
        spec.alphaMult = aMult
        local scale, alpha = BlueK9Logic.computeVfxParams(spec.intensity, cat, distF, rampFactor, sMult, aMult)

        local existing = emitters[key]
        if existing then
            -- If entity handle changed (streamed out & back in), respawn cleanly
            local entityChanged = (spec.entity ~= nil and existing.entity ~= spec.entity)
            if entityChanged or (existing.entity and not DoesEntityExist(existing.entity)) then
                removeEmitter(key)
                existing = nil
            end
        end

        if existing then
            existing.intensity = spec.intensity
            existing.coords = spec.coords
            existing.entity = spec.entity
            existing.scaleMult = sMult
            existing.alphaMult = aMult
            if spec.kind == 'trail' and spec.coords then
                local newH = tonumber(spec.heading) or 0.0
                if math.abs((existing.heading or 0.0) - newH) > 5.0 then
                    local off = existing.offset or vec3(0.0, 0.0, 0.20)
                    SetParticleFxLoopedOffsets(
                        existing.handle,
                        spec.coords.x + off.x, spec.coords.y + off.y, spec.coords.z + off.z,
                        0.0, 0.0, newH + 0.0
                    )
                    existing.heading = newH
                end
            end
            if math.abs(existing.scale - scale) > 0.015 then
                SetParticleFxLoopedScale(existing.handle, scale)
                existing.scale = scale
            end
            if math.abs(existing.alpha - alpha) > 0.02 then
                SetParticleFxLoopedAlpha(existing.handle, alpha)
                existing.alpha = alpha
            end
        else
            local em = spawnEmitter(spec, scale, alpha, scanGeneration)
            if em then
                emitters[key] = em
            end
        end
    end
end

---Smoothly update scale/alpha of active emitters between server scans (for ramp-up and movement distance fade).
---@param rampFactor number 0.0..1.0
function K9Vfx.tick(rampFactor)
    if not next(emitters) then return end

    local k9Coords = GetEntityCoords(PlayerPedId())
    local fadeFrac = tonumber(Config.Vfx.FadeStartFraction) or 0.65

    for key, em in pairs(emitters) do
        local pos
        if em.entity then
            if not DoesEntityExist(em.entity) then
                removeEmitter(key)
            else
                pos = GetEntityCoords(em.entity)
            end
        else
            pos = em.coords
        end

        if pos then
            local dist = #(k9Coords - pos)
            if dist > (em.maxRange + 2.0) then
                removeEmitter(key)
            else
                local distF = BlueK9Logic.distanceFactor(dist, em.maxRange, fadeFrac)
                local scale, alpha = BlueK9Logic.computeVfxParams(em.intensity, em.category, distF, rampFactor, em.scaleMult, em.alphaMult)
                if math.abs(em.scale - scale) > 0.01 then
                    SetParticleFxLoopedScale(em.handle, scale)
                    em.scale = scale
                end
                if math.abs(em.alpha - alpha) > 0.015 then
                    SetParticleFxLoopedAlpha(em.handle, alpha)
                    em.alpha = alpha
                end
            end
        end
    end
end

AddEventHandler('onResourceStop', function(res)
    if res == GetCurrentResourceName() then
        K9Vfx.clearAll()
        for asset in pairs(loadedAssets) do RemoveNamedPtfxAsset(asset) end
        loadedAssets = {}
    end
end)
