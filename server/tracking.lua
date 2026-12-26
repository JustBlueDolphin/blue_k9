-- Server-side human scent breadcrumb tracker for blue_k9.
-- Maintains a lightweight rolling trail for moving players and tracks recent vehicle drivers
-- so a K9 with the 'tracking' skill can lock onto fleeing suspects or sniff abandoned vehicles.

K9Tracking = {}

-- trails[identifier] = {
--     identifier = string,
--     src = number?,
--     bucket = number,
--     points = { { x = number, y = number, z = number, t = number }, ... },
--     lastX = number, lastY = number, lastZ = number,
-- }
local trails = {}

-- vehicleLastDriver[netId] = { identifier = string, t = number }
local vehicleLastDriver = {}

-- srcToIdentifier[src] = identifier (character ids only: license:/src: fallbacks are re-read until a character loads)
local srcToIdentifier = {}

-- washCooldown[src] = os.time() the next water wash is accepted
local washCooldown = {}

---Character identifier for `src`, cached once it is a real character id.
local function identifierOf(src)
    local identifier = srcToIdentifier[src]
    if identifier then return identifier end
    identifier = Bridge.getIdentifier(src)
    if identifier and not identifier:find('^license:') and not identifier:find('^src:') then
        srcToIdentifier[src] = identifier
    end
    return identifier
end

-- activeRagRecorders[src] = { ragId, trailId, startedAt, lastMovedAt, maxDuration, idleStop }
local activeRagRecorders = {}

-- crimeScenes[sceneId] = { id, x, y, z, bucket, label, suspects = { [identifier] = true }, createdAt, expiresAt }
local crimeScenes = {}
local nextCrimeSceneId = 0

---@param ragId string
---@return string
function K9Tracking.ragIdentifier(ragId)
    return 'rag:' .. tostring(ragId)
end

---@param identifier string?
---@return boolean
function K9Tracking.isTrainingTrail(identifier)
    return type(identifier) == 'string' and string.sub(identifier, 1, 4) == 'rag:'
end

---@param identifier string?
---@return boolean
function K9Tracking.isCrimeSceneIdentifier(identifier)
    return type(identifier) == 'string' and string.sub(identifier, 1, 6) == 'crime:'
end

---@param ragId string
---@return boolean
function K9Tracking.hasRagTrail(ragId)
    local trail = trails[K9Tracking.ragIdentifier(ragId)]
    return trail ~= nil and #trail.points > 0
end

local function nowSec()
    return GetGameTimer() / 1000.0
end

local function dist3(ax, ay, az, bx, by, bz)
    local dx, dy, dz = ax - bx, ay - by, az - bz
    return math.sqrt(dx * dx + dy * dy + dz * dz)
end

local function pruneTrail(trail, now, lifetime)
    local points = trail.points
    local keep = {}
    for i = 1, #points do
        if (now - points[i].t) < lifetime then
            keep[#keep + 1] = points[i]
        end
    end
    trail.points = keep
end

---Wash away / break a player's recent scent trail (e.g. when swimming in deep water).
---@param src number
function K9Tracking.washTrail(src)
    if not Config.Tracking.Enabled or not Config.Tracking.WaterBreaksTrail then return end
    local identifier = identifierOf(src)
    if not identifier then return end
    local trail = trails[identifier]
    if trail then
        trail.points = {}
        trail.lastX = nil
    end
end

---Record a player's current position if they have moved far enough on foot.
---@param leoSet table<number, true>? on-duty LEOs built once per tick; nil = ask the bridge for this player
local function samplePlayer(src, now, lifetime, minDist, maxPoints, leoSet)
    local ped = GetPlayerPed(src)
    if not ped or ped == 0 or not DoesEntityExist(ped) then return end

    if Config.Tracking.IgnoreLeoTrails then
        if leoSet then
            if leoSet[src] then return end
        elseif Bridge.isOnDutyLeo(src) then
            return
        end
    end

    local identifier = identifierOf(src)
    if not identifier then return end

    local veh = GetVehiclePedIsIn(ped, false)
    if veh and veh ~= 0 then
        local netId = NetworkGetNetworkIdFromEntity(veh)
        -- only the driver is the car's last driver; a passenger must not leave the driver's scent on it
        if netId and netId > 0 and GetPedInVehicleSeat(veh, -1) == ped then
            vehicleLastDriver[netId] = { identifier = identifier, t = now }
        end
        if Config.Tracking.PauseInVehicle then
            return
        end
    end

    local coords = GetEntityCoords(ped)
    local bucket = GetPlayerRoutingBucket(src)

    local trail = trails[identifier]
    if not trail then
        trail = {
            identifier = identifier,
            src = src,
            bucket = bucket,
            points = {},
        }
        trails[identifier] = trail
    end

    trail.src = src
    trail.bucket = bucket

    if trail.lastX then
        local moved = dist3(coords.x, coords.y, coords.z, trail.lastX, trail.lastY, trail.lastZ)
        if moved < minDist then
            return
        end
    end

    trail.lastX = coords.x
    trail.lastY = coords.y
    trail.lastZ = coords.z

    local pts = trail.points
    local heading = tonumber(GetEntityHeading(ped)) or 0.0
    local prev = pts[#pts]
    if prev then
        local dx = coords.x - prev.x
        local dy = coords.y - prev.y
        if (dx * dx + dy * dy) > 0.04 then
            local travelHeading = BlueK9Logic.headingFromVector(dx, dy)
            prev.h = travelHeading
            heading = travelHeading
        end
    end

    pts[#pts + 1] = {
        x = coords.x,
        y = coords.y,
        z = coords.z,
        h = heading,
        t = now,
    }

    if #pts > maxPoints then
        table.remove(pts, 1)
    end

    -- Opportunistic expiry cleanup
    if #pts > 0 and (now - pts[1].t) >= lifetime then
        pruneTrail(trail, now, lifetime)
    end
end

---Look up the most recent driver identifier recorded for a vehicle netId.
---@param netId number
---@return string?
function K9Tracking.getVehicleLastDriver(netId)
    local entry = vehicleLastDriver[netId]
    if not entry then return nil end
    local lifetime = tonumber(Config.Tracking.TrailLifetimeSeconds) or 180
    if (nowSec() - entry.t) > (lifetime * 2) then
        vehicleLastDriver[netId] = nil
        return nil
    end
    return entry.identifier
end

---Find the nearest fresh crime scene or ground trail to `k9Src` within `maxDist` (excluding `k9Src`'s own identifier).
---@param k9Src number
---@param maxDist number
---@return { identifier: string, targetSrc: number?, label: string?, age: number, distance: number, isCrimeScene: boolean? }?
function K9Tracking.findNearestTrail(k9Src, maxDist)
    if not Config.Tracking.Enabled then return nil end
    local k9Ped = GetPlayerPed(k9Src)
    if not k9Ped or k9Ped == 0 then return nil end

    local k9Coords = GetEntityCoords(k9Ped)
    local k9Bucket = GetPlayerRoutingBucket(k9Src)
    local selfId = Bridge.getIdentifier(k9Src)
    local now = nowSec()
    local lifetime = tonumber(Config.Tracking.TrailLifetimeSeconds) or 180

    -- Prioritize active dispatch crime scene anchors when K9 is on scene so fleeing suspects beat bystander noise
    local csCfg = Config.Tracking.CrimeScenes
    if csCfg and csCfg.Enabled then
        local sniffRadius = math.max(maxDist, tonumber(csCfg.SniffRadius) or 14.0)
        local bestScene = nil
        for _, scene in pairs(crimeScenes) do
            if scene.bucket == k9Bucket and scene.expiresAt > now then
                local hasOtherSuspect = false
                for sid in pairs(scene.suspects) do
                    if sid ~= selfId then
                        hasOtherSuspect = true
                        break
                    end
                end
                if hasOtherSuspect then
                    local d = dist3(k9Coords.x, k9Coords.y, k9Coords.z, scene.x, scene.y, scene.z)
                    if d <= sniffRadius and (not bestScene or d < bestScene.distance) then
                        bestScene = {
                            identifier = 'crime:' .. tostring(scene.id),
                            label = scene.label and ('Crime Scene: ' .. scene.label) or 'Crime Scene Trail',
                            age = now - scene.createdAt,
                            distance = d,
                            isCrimeScene = true,
                        }
                    end
                end
            end
        end
        if bestScene then
            return bestScene
        end
    end

    local best = nil
    for identifier, trail in pairs(trails) do
        if identifier ~= selfId and trail.bucket == k9Bucket then
            local pts = trail.points
            local effLife = (trail.crimeBoostUntil and trail.crimeBoostUntil > now)
                and math.max(lifetime, tonumber(csCfg and csCfg.LifetimeSeconds) or 300)
                or lifetime
            for i = #pts, 1, -1 do
                local pt = pts[i]
                local age = now - pt.t
                if age < effLife then
                    local d = dist3(k9Coords.x, k9Coords.y, k9Coords.z, pt.x, pt.y, pt.z)
                    if d <= maxDist then
                        if not best or d < best.distance then
                            best = {
                                identifier = identifier,
                                targetSrc = trail.src,
                                age = age,
                                distance = d,
                            }
                        end
                    end
                end
            end
        end
    end

    return best
end

---Collect visible trail breadcrumbs for `k9Src` during an active Scent Mode scan.
---@param k9Src number
---@param lockedIdentifier string?
---@param rangeBonus number?
---@param lifetimeMult number?
---@return { x: number, y: number, z: number, freshness: number, locked: boolean }[]
function K9Tracking.getBreadcrumbsForScan(k9Src, lockedIdentifier, rangeBonus, lifetimeMult)
    if not Config.Tracking.Enabled then return {} end
    local k9Ped = GetPlayerPed(k9Src)
    if not k9Ped or k9Ped == 0 then return {} end

    local bonus = tonumber(rangeBonus) or 0.0
    local lifeMult = tonumber(lifetimeMult) or 1.0
    if lifeMult < 0.15 then lifeMult = 0.15 end
    local k9Coords = GetEntityCoords(k9Ped)
    local k9Bucket = GetPlayerRoutingBucket(k9Src)
    local selfId = Bridge.getIdentifier(k9Src)
    local now = nowSec()
    local lifetime = (tonumber(Config.Tracking.TrailLifetimeSeconds) or 180) * lifeMult
    local maxVisible = tonumber(Config.Tracking.MaxVisibleBreadcrumbs) or 22
    local out = {}

    if lockedIdentifier then
        local viewRange = (tonumber(Config.Tracking.TrackViewRange) or 40.0) + bonus
        local csCfg = Config.Tracking.CrimeScenes
        local crimeLife = (tonumber(csCfg and csCfg.LifetimeSeconds) or 300) * lifeMult

        if K9Tracking.isCrimeSceneIdentifier(lockedIdentifier) then
            local sceneId = tonumber(string.sub(lockedIdentifier, 7))
            local scene = sceneId and crimeScenes[sceneId] or nil
            if scene and scene.bucket == k9Bucket and scene.expiresAt > now then
                for sid in pairs(scene.suspects) do
                    if sid ~= selfId then
                        local trail = trails[sid]
                        if trail and trail.bucket == k9Bucket then
                            local pts = trail.points
                            for i = #pts, 1, -1 do
                                local pt = pts[i]
                                local age = now - pt.t
                                local freshness = BlueK9Logic.trailFreshness(age, math.max(lifetime, crimeLife))
                                if freshness > 0.0 then
                                    local d = dist3(k9Coords.x, k9Coords.y, k9Coords.z, pt.x, pt.y, pt.z)
                                    if d <= viewRange then
                                        out[#out + 1] = {
                                            x = pt.x,
                                            y = pt.y,
                                            z = pt.z,
                                            h = math.floor((tonumber(pt.h) or 0.0) * 10 + 0.5) / 10,
                                            freshness = math.floor(freshness * 1000 + 0.5) / 1000,
                                            locked = true,
                                            dist = d,
                                        }
                                    end
                                end
                            end
                        end
                    end
                end
                table.sort(out, function(a, b)
                    if a.freshness ~= b.freshness then return a.freshness > b.freshness end
                    return a.dist < b.dist
                end)
                if #out > maxVisible then
                    for i = #out, maxVisible + 1, -1 do out[i] = nil end
                end
            end
            return out
        end

        local trail = trails[lockedIdentifier]
        if trail and trail.bucket == k9Bucket then
            local effLife = (trail.crimeBoostUntil and trail.crimeBoostUntil > now)
                and math.max(lifetime, crimeLife)
                or lifetime
            local pts = trail.points
            -- Walk newest-to-oldest so freshest footprints get priority if capped
            for i = #pts, 1, -1 do
                local pt = pts[i]
                local age = now - pt.t
                local freshness = BlueK9Logic.trailFreshness(age, effLife)
                if freshness > 0.0 then
                    local d = dist3(k9Coords.x, k9Coords.y, k9Coords.z, pt.x, pt.y, pt.z)
                    if d <= viewRange then
                        out[#out + 1] = {
                            x = pt.x,
                            y = pt.y,
                            z = pt.z,
                            h = math.floor((tonumber(pt.h) or 0.0) * 10 + 0.5) / 10,
                            freshness = math.floor(freshness * 1000 + 0.5) / 1000,
                            locked = true,
                            dist = d,
                        }
                        if #out >= maxVisible then break end
                    end
                end
            end
        end
        return out
    end

    if not Config.Tracking.ShowNearbyTrailsWhenUnlocked then
        return out
    end

    local passiveRange = (tonumber(Config.Tracking.PassiveTrailRange) or 14.0) + bonus
    local csCfg = Config.Tracking.CrimeScenes
    local crimeLife = (tonumber(csCfg and csCfg.LifetimeSeconds) or 300) * lifeMult
    for identifier, trail in pairs(trails) do
        if identifier ~= selfId and trail.bucket == k9Bucket then
            local pts = trail.points
            local effLife = (trail.crimeBoostUntil and trail.crimeBoostUntil > now)
                and math.max(lifetime, crimeLife)
                or lifetime
            for i = #pts, 1, -1 do
                local pt = pts[i]
                local age = now - pt.t
                local freshness = BlueK9Logic.trailFreshness(age, effLife)
                if freshness > 0.0 then
                    local d = dist3(k9Coords.x, k9Coords.y, k9Coords.z, pt.x, pt.y, pt.z)
                    if d <= passiveRange then
                        out[#out + 1] = {
                            x = pt.x,
                            y = pt.y,
                            z = pt.z,
                            h = math.floor((tonumber(pt.h) or 0.0) * 10 + 0.5) / 10,
                            -- Passive unlocked trails render softer than a locked scent
                            freshness = math.floor((freshness * 0.65) * 1000 + 0.5) / 1000,
                            locked = false,
                            dist = d,
                        }
                    end
                end
            end
        end
    end

    table.sort(out, function(a, b)
        if a.freshness ~= b.freshness then
            return a.freshness > b.freshness
        end
        return a.dist < b.dist
    end)

    if #out > maxVisible then
        for i = #out, maxVisible + 1, -1 do
            out[i] = nil
        end
    end

    return out
end

---Register an immediate breadcrumb for `src` (useful right when locking onto a stationary suspect).
---@param src number
function K9Tracking.touchPlayer(src)
    if not Config.Tracking.Enabled then return end
    local lifetime = tonumber(Config.Tracking.TrailLifetimeSeconds) or 180
    local maxPoints = tonumber(Config.Tracking.MaxPointsPerPlayer) or 60
    samplePlayer(src, nowSec(), lifetime, 0.0, maxPoints)
end

local function finishRagRecording(src, reason)
    local rec = activeRagRecorders[src]
    if not rec then return end
    activeRagRecorders[src] = nil
    local trail = trails[rec.trailId]
    local ptCount = trail and #trail.points or 0
    if reason ~= 'dropped' and reason ~= 'cleared' then
        TriggerClientEvent('blue_k9:client:notify', src,
            ('Scent rag trail set (%d points). A K9 can now sniff the rag to follow your scent!'):format(ptCount),
            'success'
        )
    end
end

---Record a breadcrumb onto an active placed `k9_scent_rag` trail (ignores LEO filter and self-exclusion).
local function sampleRagRecorder(src, rec, now, lifetime, minDist, maxPoints)
    local ped = GetPlayerPed(src)
    if not ped or ped == 0 or not DoesEntityExist(ped) then
        finishRagRecording(src, 'dropped')
        return
    end

    if (now - rec.startedAt) >= rec.maxDuration then
        finishRagRecording(src, 'max_duration')
        return
    end

    local veh = GetVehiclePedIsIn(ped, false)
    if veh and veh ~= 0 then
        finishRagRecording(src, 'vehicle')
        return
    end

    local trail = trails[rec.trailId]
    if not trail then
        activeRagRecorders[src] = nil
        return
    end

    local coords = GetEntityCoords(ped)
    trail.bucket = GetPlayerRoutingBucket(src)

    local moved = trail.lastX and dist3(coords.x, coords.y, coords.z, trail.lastX, trail.lastY, trail.lastZ) or math.huge
    if moved < minDist then
        if #trail.points >= 2 and (now - rec.lastMovedAt) >= rec.idleStop then
            finishRagRecording(src, 'idle')
        end
        return
    end

    rec.lastMovedAt = now
    trail.lastX = coords.x
    trail.lastY = coords.y
    trail.lastZ = coords.z

    local pts = trail.points
    local heading = tonumber(GetEntityHeading(ped)) or 0.0
    local prev = pts[#pts]
    if prev then
        local dx = coords.x - prev.x
        local dy = coords.y - prev.y
        if (dx * dx + dy * dy) > 0.04 then
            local travelHeading = BlueK9Logic.headingFromVector(dx, dy)
            prev.h = travelHeading
            heading = travelHeading
        end
    end

    pts[#pts + 1] = {
        x = coords.x,
        y = coords.y,
        z = coords.z,
        h = heading,
        t = now,
    }

    if #pts > maxPoints then
        table.remove(pts, 1)
    end
    if #pts > 0 and (now - pts[1].t) >= lifetime then
        pruneTrail(trail, now, lifetime)
    end
end

---Start recording a directional human scent trail anchored at a placed `k9_scent_rag`.
---@param src number
---@param ragId string
---@param startCoords vector3
function K9Tracking.startRagTrail(src, ragId, startCoords)
    local ped = GetPlayerPed(src)
    local now = nowSec()
    local ragCfg = Config.TrainingProps and Config.TrainingProps.ScentRag or {}
    local trailId = K9Tracking.ragIdentifier(ragId)
    local heading = (ped and ped ~= 0 and DoesEntityExist(ped)) and (tonumber(GetEntityHeading(ped)) or 0.0) or 0.0

    trails[trailId] = {
        identifier = trailId,
        src = nil,
        isRag = true,
        bucket = GetPlayerRoutingBucket(src),
        lastX = startCoords.x,
        lastY = startCoords.y,
        lastZ = startCoords.z,
        points = {
            {
                x = startCoords.x,
                y = startCoords.y,
                z = startCoords.z,
                h = heading,
                t = now,
            },
        },
    }

    activeRagRecorders[src] = {
        ragId = ragId,
        trailId = trailId,
        startedAt = now,
        lastMovedAt = now,
        maxDuration = tonumber(ragCfg.MaxRecordSeconds) or 40,
        idleStop = tonumber(ragCfg.IdleStopSeconds) or 6,
    }
end

---Clear a placed scent rag's trail when the rag is picked back up.
---@param ragId string
function K9Tracking.clearRagTrail(ragId)
    local trailId = K9Tracking.ragIdentifier(ragId)
    trails[trailId] = nil
    for recSrc, rec in pairs(activeRagRecorders) do
        if rec.trailId == trailId then
            finishRagRecording(recSrc, 'cleared')
        end
    end
end

---Register a crime scene from a police dispatch alert, capturing all non-LEO suspects currently in the area
---so arriving K9 units can sniff the scene and follow where the fleeing suspect(s) ran.
---@param coords vector3|table
---@param label string?
---@param suspectSrc number?
---@param bucket number?
---@return number? sceneId, number suspectCount
function K9Tracking.registerCrimeScene(coords, label, suspectSrc, bucket)
    local csCfg = Config.Tracking and Config.Tracking.CrimeScenes
    if not Config.Tracking.Enabled or not csCfg or not csCfg.Enabled then
        return nil, 0
    end
    if type(coords) ~= 'table' and type(coords) ~= 'vector3' then
        return nil, 0
    end
    local cx = tonumber(coords.x)
    local cy = tonumber(coords.y)
    local cz = tonumber(coords.z)
    if not cx or not cy or not cz then
        return nil, 0
    end

    local now = nowSec()
    local captureRadius = tonumber(csCfg.CaptureRadius) or 22.0
    local crimeLifetime = tonumber(csCfg.LifetimeSeconds) or 300
    local maxPoints = tonumber(Config.Tracking.MaxPointsPerPlayer) or 60
    local targetBucket = tonumber(bucket) or (suspectSrc and GetPlayerRoutingBucket(suspectSrc)) or 0

    local captured = {}
    local capturedCount = 0

    local function capturePlayer(pSrc)
        if not pSrc or pSrc <= 0 then return end
        if Config.Tracking.IgnoreLeoTrails and Bridge.isOnDutyLeo(pSrc) then return end
        local ped = GetPlayerPed(pSrc)
        if not ped or ped == 0 or not DoesEntityExist(ped) then return end
        local id = identifierOf(pSrc)
        if not id or captured[id] then return end
        -- Seed a fresh breadcrumb right at the crime scene even if the suspect was standing still
        samplePlayer(pSrc, now, crimeLifetime, 0.0, maxPoints)
        if trails[id] then
            trails[id].crimeBoostUntil = now + crimeLifetime
        end
        captured[id] = true
        capturedCount = capturedCount + 1
    end

    if tonumber(suspectSrc) then
        capturePlayer(tonumber(suspectSrc))
    end

    local players = GetPlayers()
    for i = 1, #players do
        local pSrc = tonumber(players[i])
        if pSrc and GetPlayerRoutingBucket(pSrc) == targetBucket then
            local ped = GetPlayerPed(pSrc)
            if ped and ped ~= 0 and DoesEntityExist(ped) then
                local pc = GetEntityCoords(ped)
                if dist3(cx, cy, cz, pc.x, pc.y, pc.z) <= captureRadius then
                    capturePlayer(pSrc)
                end
            end
        end
    end

    if capturedCount == 0 then
        return nil, 0
    end

    -- Merge into an existing crime scene within 12m created in the last 20s (avoids duplicate anchors on multi-shot calls)
    for _, existing in pairs(crimeScenes) do
        if existing.bucket == targetBucket
            and (now - existing.createdAt) <= 20.0
            and dist3(cx, cy, cz, existing.x, existing.y, existing.z) <= 12.0
        then
            for sid in pairs(captured) do
                existing.suspects[sid] = true
            end
            existing.expiresAt = math.max(existing.expiresAt, now + crimeLifetime)
            return existing.id, capturedCount
        end
    end

    nextCrimeSceneId = nextCrimeSceneId + 1
    local cleanLabel = (type(label) == 'string' and label ~= '') and label:sub(1, 48) or 'Dispatch Alert'
    crimeScenes[nextCrimeSceneId] = {
        id = nextCrimeSceneId,
        x = cx,
        y = cy,
        z = cz,
        bucket = targetBucket,
        label = cleanLabel,
        suspects = captured,
        createdAt = now,
        expiresAt = now + crimeLifetime,
    }

    if Config.Debug then
        print(('[blue_k9] Crime scene #%d (%s) captured %d suspect(s) at %.1f, %.1f, %.1f'):format(
            nextCrimeSceneId, cleanLabel, capturedCount, cx, cy, cz
        ))
    end

    return nextCrimeSceneId, capturedCount
end

-- Optional dispatch integration (zero dependency when no dispatch script is installed)
do
    local csCfg = Config.Tracking and Config.Tracking.CrimeScenes
    if csCfg and csCfg.Enabled then
        local mode = type(csCfg.Dispatch) == 'string' and csCfg.Dispatch:lower() or 'auto'

        local function extractCoords(data)
            if type(data) ~= 'table' then return nil end
            if type(data.coords) == 'table' or type(data.coords) == 'vector3' then return data.coords end
            if tonumber(data.x) and tonumber(data.y) and tonumber(data.z) then
                return { x = tonumber(data.x), y = tonumber(data.y), z = tonumber(data.z) }
            end
            return nil
        end

        local function handleDispatchPayload(data, explicitSrc)
            if type(data) ~= 'table' then return end
            local c = extractCoords(data)
            if not c then return end
            local lbl = data.title or data.message or data.text or data.codeName or data.code or 'Dispatch Alert'
            K9Tracking.registerCrimeScene(c, tostring(lbl), explicitSrc)
        end

        local function wantsResource(resName)
            if mode == 'none' or mode == 'off' or mode == 'false' then return false end
            if mode == 'auto' then return true end
            return mode == resName
        end

        -- Direct local hook for custom robbery / crime scripts (server-only, never net-registered)
        AddEventHandler('blue_k9:server:crimeScene', function(coords, label, suspectSrc)
            K9Tracking.registerCrimeScene(coords, label, suspectSrc)
        end)

        -- Built-in optional dispatch hooks; each checks GetResourceState so unused resources are ignored cleanly
        local dispatchHooks = {
            { resource = 'blue_dispatch', event = 'blue_dispatch:server:callCreated' },
            { resource = 'ps-dispatch', event = 'ps-dispatch:server:notify' },
            { resource = 'cd_dispatch', event = 'cd_dispatch:AddNotification' },
            { resource = 'rcore_dispatch', event = 'rcore_dispatch:server:sendAlert' },
        }

        for i = 1, #dispatchHooks do
            local hook = dispatchHooks[i]
            if wantsResource(hook.resource) then
                AddEventHandler(hook.event, function(data)
                    if GetResourceState(hook.resource) ~= 'started' then return end
                    local srcNum = tonumber(source)
                    handleDispatchPayload(data, (srcNum and srcNum > 0) and srcNum or nil)
                end)
            end
        end

        if type(csCfg.ExtraEvents) == 'table' then
            for i = 1, #csCfg.ExtraEvents do
                local evName = csCfg.ExtraEvents[i]
                if type(evName) == 'string' and evName ~= '' then
                    AddEventHandler(evName, function(data)
                        local srcNum = tonumber(source)
                        handleDispatchPayload(data, (srcNum and srcNum > 0) and srcNum or nil)
                    end)
                end
            end
        end
    end
end

AddEventHandler('playerDropped', function()
    local src = source
    local identifier = srcToIdentifier[src]
    srcToIdentifier[src] = nil
    washCooldown[src] = nil
    activeRagRecorders[src] = nil
    if identifier and trails[identifier] then
        trails[identifier].src = nil
    end
end)

-- Character switch: the next character on this source has another identifier.
local function forgetCharacter(src)
    local identifier = srcToIdentifier[src]
    srcToIdentifier[src] = nil
    if identifier and trails[identifier] then
        trails[identifier].src = nil
    end
end
AddEventHandler('qbx_core:server:playerLoggedOut', forgetCharacter)
AddEventHandler('QBCore:Server:PlayerLoaded', function(player) forgetCharacter(player.PlayerData.source) end)
AddEventHandler('esx:playerLoaded', forgetCharacter)

RegisterNetEvent('blue_k9:server:waterWash', function()
    local src = source
    -- The client reports this; one wash per 20 s, and never from a car (a boat or a car in water is not swimming).
    local now = os.time()
    if washCooldown[src] and now < washCooldown[src] then return end
    local ped = GetPlayerPed(src)
    if not ped or ped == 0 or GetVehiclePedIsIn(ped, false) ~= 0 then return end
    washCooldown[src] = now + 20
    K9Tracking.washTrail(src)
    if Config.ResidualScent and Config.ResidualScent.Enabled and Config.ResidualScent.WaterClearsResidual and K9Residual then
        K9Residual.clearPlayer(src)
    end
end)

CreateThread(function()
    local gcCounter = 0
    while true do
        local interval = tonumber(Config.Tracking.RecordIntervalMs) or 2500
        if interval < 500 then interval = 500 end
        Wait(interval)

        if Config.Tracking.Enabled then
            local now = nowSec()
            local lifetime = tonumber(Config.Tracking.TrailLifetimeSeconds) or 180
            local minDist = tonumber(Config.Tracking.MinMoveDistance) or 3.0
            local maxPoints = tonumber(Config.Tracking.MaxPointsPerPlayer) or 60

            local leoSet = Config.Tracking.IgnoreLeoTrails and Bridge.onDutyLeoSet() or nil
            local players = GetPlayers()
            for i = 1, #players do
                local src = tonumber(players[i])
                if src then
                    samplePlayer(src, now, lifetime, minDist, maxPoints, leoSet)
                end
            end

            for recSrc, rec in pairs(activeRagRecorders) do
                sampleRagRecorder(recSrc, rec, now, lifetime, minDist, maxPoints)
            end

            -- Periodic stale trail & vehicle driver cleanup
            gcCounter = gcCounter + 1
            if gcCounter >= 20 then
                gcCounter = 0
                for id, trail in pairs(trails) do
                    local effLife = (trail.crimeBoostUntil and trail.crimeBoostUntil > now)
                        and math.max(lifetime, tonumber(Config.Tracking.CrimeScenes and Config.Tracking.CrimeScenes.LifetimeSeconds) or 300)
                        or lifetime
                    pruneTrail(trail, now, effLife)
                    if #trail.points == 0 and not trail.src then
                        trails[id] = nil
                    end
                end
                for sid, scene in pairs(crimeScenes) do
                    if scene.expiresAt <= now then
                        crimeScenes[sid] = nil
                    end
                end
                for netId, entry in pairs(vehicleLastDriver) do
                    if (now - entry.t) > (lifetime * 2) then
                        vehicleLastDriver[netId] = nil
                    end
                end
            end
        end
    end
end)
