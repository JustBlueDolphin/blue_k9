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

-- srcToIdentifier[src] = identifier
local srcToIdentifier = {}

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
    local identifier = srcToIdentifier[src] or Bridge.getIdentifier(src)
    if not identifier then return end
    local trail = trails[identifier]
    if trail then
        trail.points = {}
        trail.lastX = nil
    end
end

---Record a player's current position if they have moved far enough on foot.
local function samplePlayer(src, now, lifetime, minDist, maxPoints)
    local ped = GetPlayerPed(src)
    if not ped or ped == 0 or not DoesEntityExist(ped) then return end

    if Config.Tracking.IgnoreLeoTrails and Bridge.isOnDutyLeo(src) then
        return
    end

    local identifier = srcToIdentifier[src]
    if not identifier then
        identifier = Bridge.getIdentifier(src)
        if not identifier then return end
        srcToIdentifier[src] = identifier
    end

    local veh = GetVehiclePedIsIn(ped, false)
    if veh and veh ~= 0 then
        local netId = NetworkGetNetworkIdFromEntity(veh)
        if netId and netId > 0 then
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
    pts[#pts + 1] = {
        x = coords.x,
        y = coords.y,
        z = coords.z,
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

---Find the nearest fresh trail to `k9Src` within `maxDist` (excluding `k9Src`'s own identifier).
---@param k9Src number
---@param maxDist number
---@return { identifier: string, targetSrc: number?, age: number, distance: number }?
function K9Tracking.findNearestTrail(k9Src, maxDist)
    if not Config.Tracking.Enabled then return nil end
    local k9Ped = GetPlayerPed(k9Src)
    if not k9Ped or k9Ped == 0 then return nil end

    local k9Coords = GetEntityCoords(k9Ped)
    local k9Bucket = GetPlayerRoutingBucket(k9Src)
    local selfId = Bridge.getIdentifier(k9Src)
    local now = nowSec()
    local lifetime = tonumber(Config.Tracking.TrailLifetimeSeconds) or 180

    local best = nil
    for identifier, trail in pairs(trails) do
        if identifier ~= selfId and trail.bucket == k9Bucket then
            local pts = trail.points
            for i = #pts, 1, -1 do
                local pt = pts[i]
                local age = now - pt.t
                if age < lifetime then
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
        local trail = trails[lockedIdentifier]
        if trail and trail.bucket == k9Bucket then
            local viewRange = (tonumber(Config.Tracking.TrackViewRange) or 40.0) + bonus
            local pts = trail.points
            -- Walk newest-to-oldest so freshest footprints get priority if capped
            for i = #pts, 1, -1 do
                local pt = pts[i]
                local age = now - pt.t
                local freshness = BlueK9Logic.trailFreshness(age, lifetime)
                if freshness > 0.0 then
                    local d = dist3(k9Coords.x, k9Coords.y, k9Coords.z, pt.x, pt.y, pt.z)
                    if d <= viewRange then
                        out[#out + 1] = {
                            x = pt.x,
                            y = pt.y,
                            z = pt.z,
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
    for identifier, trail in pairs(trails) do
        if identifier ~= selfId and trail.bucket == k9Bucket then
            local pts = trail.points
            for i = #pts, 1, -1 do
                local pt = pts[i]
                local age = now - pt.t
                local freshness = BlueK9Logic.trailFreshness(age, lifetime)
                if freshness > 0.0 then
                    local d = dist3(k9Coords.x, k9Coords.y, k9Coords.z, pt.x, pt.y, pt.z)
                    if d <= passiveRange then
                        out[#out + 1] = {
                            x = pt.x,
                            y = pt.y,
                            z = pt.z,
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

AddEventHandler('playerDropped', function()
    local src = source
    local identifier = srcToIdentifier[src]
    srcToIdentifier[src] = nil
    if identifier and trails[identifier] then
        trails[identifier].src = nil
    end
end)

RegisterNetEvent('blue_k9:server:waterWash', function()
    local src = source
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

            local players = GetPlayers()
            for i = 1, #players do
                local src = tonumber(players[i])
                if src then
                    samplePlayer(src, now, lifetime, minDist, maxPoints)
                end
            end

            -- Periodic stale trail & vehicle driver cleanup
            gcCounter = gcCounter + 1
            if gcCounter >= 20 then
                gcCounter = 0
                for id, trail in pairs(trails) do
                    pruneTrail(trail, now, lifetime)
                    if #trail.points == 0 and not trail.src then
                        trails[id] = nil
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
