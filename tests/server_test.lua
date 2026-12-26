-- Run from the resource root with Lua 5.4+. Walks the server callbacks and the handler check on a small fake server.
local function vec(x, y, z) return { x = x, y = y, z = z } end

local function clone(value)
    if type(value) ~= 'table' then return value end
    local result = {}
    for k, v in pairs(value) do result[k] = clone(v) end
    return result
end

local DOG, SUSPECT = 1, 2
local clock, bagReads = 100000, 0
local callbacks, sent, saved, down = {}, {}, nil, {}
local me, keys, notes, looksLikeDog = DOG, {}, {}, false -- the player who presses F6
local health, exported, slowReads = {}, {}, false
local job = { name = 'police', type = 'leo', grade = { level = 1 }, onduty = true }
local pockets = { [SUSPECT] = { { name = 'weed_og-kush', count = 10, metadata = {} } } }
local bags = {} -- saved bags the inventory no longer holds in memory

local inventory = {}
function inventory:GetInventoryItems(id) return pockets[id] or false end

local function characterOf(src)
    local isDog = src == DOG
    return { PlayerData = {
        citizenid = isDog and 'DOG' or 'SUSPECT',
        charinfo = { firstname = isDog and 'Rex' or 'Sam', lastname = 'Test' },
        job = isDog and job or { name = 'unemployed', grade = { level = 0 }, onduty = true },
    } }
end

local env = setmetatable({
    vec3 = vec,
    json = { encode = clone, decode = clone },
    joaat = function(name) return name end,
    lib = {
        callback = {
            register = function(name, cb) callbacks[name] = cb end,
            await = function(name) return callbacks[name](me) end,
        },
        addKeybind = function(bind) keys[bind.name] = bind.onPressed end,
        notify = function(note) notes[#notes + 1] = note.description end,
    },
    exports = setmetatable({
        ox_inventory = inventory,
        qbx_core = {
            GetPlayer = function(_, src) return characterOf(src) end,
            GetPlayerData = function() return { job = job } end,
        },
    }, { __call = function(_, name, fn) exported[name] = fn end }),
    MySQL = {
        query = { await = function(sql, args)
            if sql:find('^SHOW') then return { {} } end
            if sql:find('FROM ox_inventory', 1, true) then
                bagReads = bagReads + 1
                if slowReads then coroutine.yield() end
                local rows = {}
                for _, id in ipairs(args[1]) do rows[#rows + 1] = bags[id] and { name = id, data = bags[id] } end
                return rows
            end
            if sql:find('^SELECT') then
                return { { identifier = 'DOG', character_name = 'Rex Test', skills = { 'hard_drugs', 'weed' }, skill_data = {
                    weed = { unlocked = true, xp = 90, unlockXp = 60 },
                    hard_drugs = { unlocked = true, xp = 90, unlockXp = 60 },
                } } }
            end
            if sql:find('^INSERT') then saved = clone(args) end
        end },
    },
    GetResourceState = function(name)
        return (name == 'qbx_core' or name == 'ox_inventory' or name == 'oxmysql') and 'started' or 'missing'
    end,
    GetGameTimer = function() return clock end,
    GetPlayerPed = function(src) return src end,
    PlayerPedId = function() return DOG end,
    DoesEntityExist = function(ped) return ped == DOG or ped == SUSPECT end,
    GetEntityModel = function(ped) return ped == DOG and 'a_c_shepherd' or 'mp_m_freemode_01' end,
    GetEntityHealth = function(ped) return health[ped] or 200 end,
    GetEntityCoords = function() return vec(0, 0, 0) end,
    GetPlayerRoutingBucket = function() return 0 end,
    GetVehiclePedIsIn = function() return 0 end,
    GetPlayers = function() return { '1', '2' } end,
    IsPlayerAceAllowed = function() return false end,
    Player = function(src) return { state = { isDead = down[src] } } end,
    GlobalState = {},
    TriggerClientEvent = function(name, src, ...) sent[#sent + 1] = { name = name, src = src, ... } end,
    AddEventHandler = function() end,
    RegisterNetEvent = function() end,
    RegisterCommand = function() end,
    Wait = function() end,
    CreateThread = function(fn) fn() end,
    K9TrainingProps = { nearby = function() return {} end },
    K9Tracking = { getBreadcrumbsForScan = function() return {} end },
    K9Ped = { isK9 = function() return looksLikeDog end },
    K9Scent = { setSkillProfile = function() end },
}, { __index = _G })

local function run(path) assert(loadfile(path, 't', env))() end
run('config.lua')
env.Config.Skills.Mode = 'all'
env.Config.VersionCheck = false
for _, path in ipairs({ 'shared/logic.lua', 'bridge/server.lua', 'server/db.lua', 'server/main.lua', 'bridge/client.lua', 'client/menu.lua' }) do run(path) end

local function has(list, id)
    for i = 1, #list do if list[i] == id then return true end end
    return false
end

local focus -- the client answers with the skills it was last given
local function scan()
    clock = clock + 1500
    local res = callbacks['blue_k9:server:scan'](DOG, { players = { SUSPECT }, focus = focus })
    for i = 1, #sent do
        if sent[i].name == 'blue_k9:client:skillProgress' then focus = sent[i][1].skills end
    end
    return res.players[1] and res.players[1].hits or {}
end

-- 1. Mode 'all' lends every skill: a find must not take skills away from the dog or from its saved profile.
focus = callbacks['blue_k9:server:toggleScentMode'](DOG, true).skills
assert(#focus == 7, 'mode all gives every skill')
assert(scan()[1].id == 'weed', 'the dog smells the weed')
assert(#focus == 7 and has(focus, 'weed') and has(focus, 'tracking'), 'the dog keeps its skills after a find')
assert(scan()[1] and scan()[1].id == 'weed', 'the dog still smells the weed on the next scan')
assert(#saved[3] == 2 and has(saved[3], 'weed') and has(saved[3], 'hard_drugs'), 'only learned skills are saved as learned')
assert(saved[4].weed.xp == 105 and saved[4].hard_drugs.xp == 90, 'earned XP is saved')

-- XP earned with a lent skill is kept, but the skill is not saved as learned.
pockets[SUSPECT] = { { name = 'WEAPON_PISTOL', count = 1, metadata = {} } }
assert(scan()[1].id == 'firearms')
assert(saved[4].firearms.xp == 15 and saved[4].firearms.unlocked == false and #saved[3] == 2)
local _, data = env.K9DB.get('DOG'), callbacks['blue_k9:server:getState'](DOG).skillData
assert(data.firearms.unlocked and data.firearms.xp == 15)

-- Forgetting one skill touches only that skill.
local forgot = callbacks['blue_k9:server:forgetSkill'](DOG, 'weed')
assert(#forgot.skills == 7 and forgot.skillData.weed.xp == 0)
assert(#saved[3] == 1 and saved[3][1] == 'hard_drugs' and saved[4].hard_drugs.xp == 90)

-- Picking the skills of a K9 keeps the XP of skills that stay and the progress on skills never learned.
job.grade.level = 3
callbacks['blue_k9:server:certifyProfile'](DOG, { identifier = 'DOG', skills = { 'hard_drugs', 'weed' } })
assert(#saved[3] == 2 and saved[4].hard_drugs.xp == 90, 'certifying keeps the XP of a skill that stays')
assert(saved[4].firearms and saved[4].firearms.xp == 15 and not saved[4].firearms.unlocked, 'certifying keeps progress on a skill never learned')
exported.SetSkills('DOG', { 'hard_drugs' })
assert(#saved[3] == 1 and saved[4].hard_drugs.xp == 90 and saved[4].weed == nil, 'SetSkills keeps the XP of a skill that stays')
assert(saved[4].firearms and saved[4].firearms.xp == 15, 'SetSkills keeps progress on a skill never learned')
env.Config.Skills.Mode = 'both'
callbacks['blue_k9:server:setSelfSkills'](DOG, { 'hard_drugs' })
assert(saved[4].firearms and saved[4].firearms.xp == 15, 'picking your own skills keeps progress on a skill never learned')
env.Config.Skills.Mode, job.grade.level = 'all', 1

-- XP earned while a skill was lent counts once drills unlock it.
local lent = { firearms = { unlocked = false, xp = 120, unlockXp = 50 } }
local learned = env.BlueK9Logic.applySkillXp(lent, 'firearms', 25, true, env.Config.Progression, env.Config.ScentCategories, 3)
assert(learned.unlockedNow and lent.firearms.xp == 120 and learned.level == 2, 'unlocking keeps earned XP')

-- 2. Bags that ox_inventory has dropped from memory are still smelled, with one read per player per minute.
local function restartScentMode()
    callbacks['blue_k9:server:toggleScentMode'](DOG, false)
    clock = clock + 120000 -- past the cooldown and the minute a bag is remembered
    focus = callbacks['blue_k9:server:toggleScentMode'](DOG, true).skills
    bagReads = 0
end
restartScentMode()
pockets[SUSPECT] = {
    { name = 'wallet', count = 1, metadata = { container = 'DEF456' } },
    { name = 'backpack', count = 1, metadata = { container = 'ABC123' } },
}
assert(#scan() == 0, 'an empty bag smells of nothing')
restartScentMode()
bags.ABC123 = { { name = 'weed_og-kush', count = 10, slot = 1 } }
local hit = scan()[1]
assert(hit and hit.id == 'weed', 'weed in a closed bag is smelled')
scan()
assert(bagReads == 1, 'all bags of a player are read together, once a minute')

-- A request that comes in while a scan waits for the database does not start another scan.
restartScentMode()
slowReads = true
local function request() return callbacks['blue_k9:server:scan'](DOG, { players = { SUSPECT } }) end
local first = coroutine.create(request)
coroutine.resume(first)
for _ = 1, 4 do coroutine.wrap(request)() end
assert(bagReads == 1, 'one scan at a time')
slowReads = false
local _, answer = coroutine.resume(first)
assert(answer and answer.players and #answer.players == 1, 'the first scan still gets its answer')
clock = clock + 1500
assert(#request().players == 1, 'the next scan runs as usual')

-- 3. A dog that is down cannot bite, nor one that was just killed: qbx_medical needs up to a second to mark it.
sent, down[DOG] = {}, true
assert(callbacks['blue_k9:server:apprehend'](DOG, SUSPECT).ok == false and #sent == 0)
down[DOG], health[DOG] = nil, 0
assert(callbacks['blue_k9:server:apprehend'](DOG, SUSPECT).ok == false and #sent == 0, 'a dog that was just killed cannot bite')
sent, health[DOG], clock = {}, nil, clock + 60000
assert(callbacks['blue_k9:server:apprehend'](DOG, SUSPECT).ok == true and sent[1].name == 'blue_k9:client:latched')

-- 4. Handler options follow the same job rule as the server.
local handler = env.ClientBridge.isOnDutyLeo
assert(handler() == true, 'police on duty is a handler')
job = { name = 'police', type = 'leo', grade = { level = 1 }, onduty = false }
assert(handler() == false, 'police off duty is not')
job = { name = 'rangers', type = 'leo', grade = { level = 0 }, onduty = true }
assert(handler() == true, 'any leo type job counts')
job = { name = 'mechanic', type = 'mechanic', grade = { level = 4 }, onduty = true }
assert(handler() == false, 'other jobs do not')

-- 5. F6 is also the tow tablet: only a dog or an officer off duty hears why the K9 menu stays shut.
local function pressF6()
    notes = {}
    keys.blue_k9_menu()
    return #notes
end
job = { name = 'tow', grade = { level = 1 }, onduty = true }
assert(pressF6() == 0, 'a tow driver gets no K9 error')
looksLikeDog = true
assert(pressF6() == 1, 'a dog without the job is told')
looksLikeDog = false
job = { name = 'police', type = 'leo', grade = { level = 1 }, onduty = false }
assert(pressF6() == 1, 'an officer off duty is told')
print('server_test: all passed')
