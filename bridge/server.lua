-- Server-side framework & inventory bridge for blue_k9.
-- Auto-detects Qbox (qbx_core), QBCore (qb-core), ESX (es_extended), or standalone,
-- and ox_inventory (primary) with QB / ESX inventory fallbacks.

Bridge = {}

local function resolveFramework()
    local cfg = Config.Access and Config.Access.Framework or 'auto'
    if cfg ~= 'auto' then return cfg end
    if GetResourceState('qbx_core') == 'started' then return 'qbx' end
    if GetResourceState('qb-core') == 'started' then return 'qb' end
    if GetResourceState('es_extended') == 'started' then return 'esx' end
    return 'standalone'
end

local function resolveInventory()
    local cfg = Config.Access and Config.Access.Inventory or 'auto'
    if cfg ~= 'auto' then return cfg end
    if GetResourceState('ox_inventory') == 'started' then return 'ox' end
    if GetResourceState('qb-inventory') == 'started' or GetResourceState('qb-core') == 'started' then return 'qb' end
    if GetResourceState('es_extended') == 'started' then return 'esx' end
    return 'none'
end

Bridge.framework = resolveFramework()
Bridge.inventory = resolveInventory()

local QBCore, ESX
if Bridge.framework == 'qb' then
    QBCore = exports['qb-core']:GetCoreObject()
elseif Bridge.framework == 'esx' then
    ESX = exports.es_extended:getSharedObject()
end

local function getPlayerObject(src)
    if Bridge.framework == 'qbx' then
        return exports.qbx_core:GetPlayer(src)
    elseif Bridge.framework == 'qb' and QBCore then
        return QBCore.Functions.GetPlayer(src)
    elseif Bridge.framework == 'esx' and ESX then
        return ESX.GetPlayerFromId(src)
    end
    return nil
end

---Return a stable character/player identifier for persistence.
---@param src number
---@return string?
function Bridge.getIdentifier(src)
    local p = getPlayerObject(src)
    if p then
        if Bridge.framework == 'esx' then
            return p.identifier
        end
        return p.PlayerData and p.PlayerData.citizenid or nil
    end

    -- Standalone / fallback: license identifier
    local license = GetPlayerIdentifierByType(src, 'license')
    if license and license ~= '' then
        return license
    end
    return ('src:%s'):format(tostring(src))
end

---Return the character's display name.
---@param src number
---@return string
function Bridge.getPlayerName(src)
    local p = getPlayerObject(src)
    if p then
        if Bridge.framework == 'esx' then
            return p.getName and p.getName() or GetPlayerName(src) or 'Unknown'
        end
        local info = p.PlayerData and p.PlayerData.charinfo
        if info and (info.firstname or info.lastname) then
            return ('%s %s'):format(info.firstname or '', info.lastname or ''):gsub('^%s+', ''):gsub('%s+$', '')
        end
    end
    return GetPlayerName(src) or ('Player %s'):format(tostring(src))
end

---Return normalized job info: { name, type, grade, boss, onduty } or nil.
---@param src number
---@return { name: string, type: string?, grade: number, boss: boolean, onduty: boolean }?
function Bridge.getJob(src)
    local p = getPlayerObject(src)
    if not p then return nil end

    if Bridge.framework == 'esx' then
        local job = p.job
        if not job then return nil end
        return {
            name = job.name or '',
            type = job.type,
            grade = tonumber(job.grade) or 0,
            boss = job.grade_name == 'boss',
            onduty = true,
        }
    end

    local job = p.PlayerData and p.PlayerData.job
    if not job then return nil end
    local gradeLevel = 0
    if type(job.grade) == 'table' then
        gradeLevel = tonumber(job.grade.level) or 0
    else
        gradeLevel = tonumber(job.grade) or 0
    end

    return {
        name = job.name or '',
        type = job.type,
        grade = gradeLevel,
        boss = job.isboss == true,
        onduty = job.onduty ~= false,
    }
end

local function isJobAllowed(job)
    if not job then return false end
    local allowedJobs = Config.Access.AllowedJobs
    if type(allowedJobs) == 'table' and allowedJobs[job.name] == true then
        return true
    end
    local allowedTypes = Config.Access.AllowedJobTypes
    if type(allowedTypes) == 'table' and job.type and allowedTypes[job.type] == true then
        return true
    end
    return false
end

---Return whether `src` is an authorized K9 / LEO officer.
---@param src number
---@param checkDuty boolean? Defaults to Config.Access.RequireOnDuty
---@return boolean
function Bridge.isAuthorizedK9(src, checkDuty)
    if not src or src <= 0 then return false end

    local ace = Config.Access.K9Ace
    if ace and ace ~= '' and IsPlayerAceAllowed(src, ace) then
        return true
    end

    if Bridge.framework == 'standalone' then
        -- If standalone and no K9Ace matched, fall back to AdminAce or allow if K9Ace is empty
        if not ace or ace == '' then return true end
        local adminAce = Config.Access.Supervisor and Config.Access.Supervisor.AdminAce
        return adminAce ~= nil and adminAce ~= '' and IsPlayerAceAllowed(src, adminAce)
    end

    local job = Bridge.getJob(src)
    if not isJobAllowed(job) then return false end

    local minGrade = tonumber(Config.Access.MinGrade) or 0
    if job.grade < minGrade then return false end

    local requireDuty = checkDuty
    if requireDuty == nil then
        requireDuty = Config.Access.RequireOnDuty == true
    end
    if requireDuty and not job.onduty then return false end

    return true
end

---Return whether `src` is an on-duty LEO (used to ignore police guns/trails when configured).
---@param src number
---@return boolean
function Bridge.isOnDutyLeo(src)
    if Bridge.framework == 'standalone' then return false end
    local job = Bridge.getJob(src)
    if not isJobAllowed(job) then return false end
    return job.onduty == true
end

---Sources of every on-duty LEO in one pass, for loops over all players. nil when the framework can't list them
---(then call Bridge.isOnDutyLeo per player).
---@return table<number, true>?
function Bridge.onDutyLeoSet()
    if Bridge.framework ~= 'qbx' then return nil end
    local out = {}
    local function add(_, list)
        for _, src in ipairs(list or {}) do out[src] = true end
    end
    local ok = pcall(function()
        for name, on in pairs(Config.Access.AllowedJobs or {}) do
            if on == true then add(exports.qbx_core:GetDutyCountJob(name)) end
        end
        for jobType, on in pairs(Config.Access.AllowedJobTypes or {}) do
            if on == true then add(exports.qbx_core:GetDutyCountType(jobType)) end
        end
    end)
    return ok and out or nil
end

---Return whether `src` can open /k9cert and certify K9 officers' skills.
---@param src number
---@return boolean
function Bridge.isSupervisor(src)
    if not src or src <= 0 then return true end
    local sup = Config.Access.Supervisor or {}

    if sup.AdminAce and sup.AdminAce ~= '' and IsPlayerAceAllowed(src, sup.AdminAce) then
        return true
    end

    if Bridge.framework == 'standalone' then
        return false
    end

    local job = Bridge.getJob(src)
    if not isJobAllowed(job) then return false end

    if sup.AllowBoss and job.boss then
        return true
    end

    if type(sup.MinGrade) == 'number' and job.grade >= sup.MinGrade then
        return true
    end

    return false
end

local savedBags, savedBagsUntil = {}, 0

---Contents of bags that ox_inventory dropped from memory, which it does some minutes after a bag was last open.
---Nobody can change a bag without loading it first, so one read a minute is enough.
---@param ids string[]
---@return table<string, table|false>
local function readSavedBags(ids)
    local now = GetGameTimer()
    if now >= savedBagsUntil then
        savedBags, savedBagsUntil = {}, now + 60000
    end
    local bags, unread = savedBags, {} -- another scan can empty savedBags during the read
    for i = 1, #ids do
        if bags[ids[i]] == nil then unread[#unread + 1] = ids[i] end
    end
    if #unread > 0 then
        local rows = MySQL.query.await("SELECT name, data FROM ox_inventory WHERE owner = '' AND name IN (?)", { unread })
        for i = 1, #unread do bags[unread[i]] = false end
        for i = 1, #rows do
            bags[rows[i].name] = rows[i].data and json.decode(rows[i].data) or false
        end
    end
    return bags
end

---Flatten ox_inventory items table, optionally recursing 1 level into container items (backpacks/bags).
---@param rawItems table?
---@param includeContainers boolean
---@param out table
local function collectOxItems(rawItems, includeContainers, out)
    if type(rawItems) ~= 'table' then return end
    local closedBags = {}
    for _, slot in pairs(rawItems) do
        if type(slot) == 'table' and type(slot.name) == 'string' then
            out[#out + 1] = {
                name = slot.name,
                count = tonumber(slot.count) or 1,
            }
            if includeContainers and type(slot.metadata) == 'table' and slot.metadata.container then
                local ok, subItems = pcall(function()
                    return exports.ox_inventory:GetInventoryItems(slot.metadata.container)
                end)
                if ok and subItems then
                    collectOxItems(subItems, false, out)
                else
                    closedBags[#closedBags + 1] = slot.metadata.container
                end
            end
        end
    end
    if #closedBags > 0 then
        local ok, bags = pcall(readSavedBags, closedBags)
        for i = 1, ok and #closedBags or 0 do
            collectOxItems(bags[closedBags[i]], false, out)
        end
    end
end

---Read a player's inventory items as a flat array of `{ name, count }`.
---@param src number
---@param includeContainers boolean?
---@return { name: string, count: number }[]
function Bridge.getPlayerItems(src, includeContainers)
    local out = {}
    local containers = includeContainers == true

    if Bridge.inventory == 'ox' then
        local ok, raw = pcall(function()
            return exports.ox_inventory:GetInventoryItems(src)
        end)
        if ok and type(raw) == 'table' then
            collectOxItems(raw, containers, out)
        end
        return out
    end

    local p = getPlayerObject(src)
    if not p then return out end

    if Bridge.framework == 'qb' or Bridge.framework == 'qbx' then
        local items = p.PlayerData and p.PlayerData.items
        if type(items) == 'table' then
            for _, slot in pairs(items) do
                if type(slot) == 'table' and type(slot.name) == 'string' then
                    out[#out + 1] = {
                        name = slot.name,
                        count = tonumber(slot.amount or slot.count) or 1,
                    }
                end
            end
        end
        local cash = p.PlayerData and p.PlayerData.money and tonumber(p.PlayerData.money.cash) or 0
        if cash > 0 then
            out[#out + 1] = { name = 'cash', count = cash }
        end
    elseif Bridge.framework == 'esx' then
        local inv = p.getInventory and p.getInventory() or {}
        for _, item in pairs(inv) do
            if type(item) == 'table' and type(item.name) == 'string' and (tonumber(item.count) or 0) > 0 then
                out[#out + 1] = { name = item.name, count = tonumber(item.count) }
            end
        end
        if p.getAccount then
            local bm = p.getAccount('black_money')
            if bm and (tonumber(bm.money) or 0) > 0 then
                out[#out + 1] = { name = 'black_money', count = tonumber(bm.money) }
            end
            local cash = p.getAccount('money')
            if cash and (tonumber(cash.money) or 0) > 0 then
                out[#out + 1] = { name = 'money', count = tonumber(cash.money) }
            end
        end
    end

    return out
end

local function trimPlate(plate)
    if type(plate) ~= 'string' then return '' end
    return (plate:gsub('^%s*(.-)%s*$', '%1'))
end

---Read vehicle trunk and/or glovebox items (ox_inventory).
---@param plate string
---@param netId number?
---@param scanTrunk boolean
---@param scanGlovebox boolean
---@param includeContainers boolean
---@return { name: string, count: number }[] trunkItems, { name: string, count: number }[] gloveboxItems
function Bridge.getVehicleItems(plate, netId, scanTrunk, scanGlovebox, includeContainers)
    local trunkItems = {}
    local gloveItems = {}
    if Bridge.inventory ~= 'ox' then
        return trunkItems, gloveItems
    end

    local cleanPlate = trimPlate(plate)
    if cleanPlate == '' then
        return trunkItems, gloveItems
    end

    if scanTrunk then
        local ok, inv = pcall(function()
            return exports.ox_inventory:GetInventory({ id = 'trunk' .. cleanPlate, netid = netId })
        end)
        if ok and type(inv) == 'table' and type(inv.items) == 'table' then
            collectOxItems(inv.items, includeContainers == true, trunkItems)
        end
    end

    if scanGlovebox then
        local ok, inv = pcall(function()
            return exports.ox_inventory:GetInventory({ id = 'glove' .. cleanPlate, netid = netId })
        end)
        if ok and type(inv) == 'table' and type(inv.items) == 'table' then
            collectOxItems(inv.items, includeContainers == true, gloveItems)
        end
    end

    return trunkItems, gloveItems
end

---Read an ox_inventory ground drop's coords and items, strictly validating `inv.type == 'drop'`.
---@param dropId string
---@param includeContainers boolean
---@return vector3? coords, { name: string, count: number }[]? items
function Bridge.getDropItems(dropId, includeContainers)
    if Bridge.inventory ~= 'ox' or type(dropId) ~= 'string' or not dropId:match('^drop%-%d+$') then
        return nil, nil
    end

    local ok, inv = pcall(function()
        return exports.ox_inventory:GetInventory(dropId)
    end)

    if not ok or type(inv) ~= 'table' or inv.type ~= 'drop' or not inv.coords then
        return nil, nil
    end

    local coords = inv.coords
    local out = {}
    collectOxItems(inv.items, includeContainers == true, out)
    return vec3(coords.x, coords.y, coords.z), out
end
