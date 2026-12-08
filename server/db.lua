-- MySQL persistence for K9 officer skill profiles (blue_k9_profiles).
-- Stores both unlocked skills and per-skill XP / unlock progress (`skill_data`).
-- Auto-creates its table and migrates older schemas on startup; degrades gracefully to memory without oxmysql.

K9DB = {}

local cache = {}
local ready = false
local hasMysql = GetResourceState('oxmysql') == 'started'

local CREATE_TABLE_SQL = [[
CREATE TABLE IF NOT EXISTS `blue_k9_profiles` (
    `identifier` VARCHAR(64) NOT NULL,
    `character_name` VARCHAR(128) DEFAULT NULL,
    `skills` TEXT NOT NULL,
    `skill_data` LONGTEXT DEFAULT NULL,
    `breed` VARCHAR(64) DEFAULT NULL,
    `notes` VARCHAR(255) DEFAULT NULL,
    `updated_by` VARCHAR(128) DEFAULT NULL,
    `updated_at` TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
    PRIMARY KEY (`identifier`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;
]]

function K9DB.waitReady()
    while not ready do
        Wait(50)
    end
end

local function decodeJson(raw)
    if type(raw) == 'table' then return raw end
    if type(raw) == 'string' and raw ~= '' then
        local ok, decoded = pcall(json.decode, raw)
        if ok and type(decoded) == 'table' then
            return decoded
        end
    end
    return nil
end

function K9DB.get(identifier)
    K9DB.waitReady()
    return cache[identifier]
end

function K9DB.getAll()
    K9DB.waitReady()
    local list = {}
    for _, profile in pairs(cache) do
        list[#list + 1] = profile
    end
    table.sort(list, function(a, b)
        return (a.characterName or a.identifier):lower() < (b.characterName or b.identifier):lower()
    end)
    return list
end

---@param identifier string
---@param data { characterName?: string, skills?: string[], skillData?: table, breed?: string, notes?: string, updatedBy?: string }
---@return table profile
function K9DB.save(identifier, data)
    K9DB.waitReady()

    local existing = cache[identifier]
    local rawSkillData = data.skillData
    local legacySkills = data.skills

    if rawSkillData == nil and legacySkills == nil and existing then
        rawSkillData = existing.skillData
        legacySkills = existing.skills
    end

    local normalizedData = BlueK9Logic.normalizeSkillData(
        rawSkillData,
        legacySkills,
        Config.ScentCategories,
        Config.Skills.MaxSkills
    )
    local unlockedSkills = BlueK9Logic.listUnlockedSkills(normalizedData, Config.ScentCategories)

    local profile = {
        identifier = identifier,
        characterName = data.characterName or (existing and existing.characterName) or identifier,
        skills = unlockedSkills,
        skillData = normalizedData,
        breed = data.breed ~= nil and data.breed or (existing and existing.breed) or nil,
        notes = data.notes ~= nil and data.notes or (existing and existing.notes) or nil,
        updatedBy = data.updatedBy or (existing and existing.updatedBy) or 'system',
        updatedAt = os.date('%Y-%m-%d %H:%M:%S'),
    }

    cache[identifier] = profile

    if hasMysql then
        MySQL.query.await(
            'INSERT INTO blue_k9_profiles (identifier, character_name, skills, skill_data, breed, notes, updated_by) '
            .. 'VALUES (?, ?, ?, ?, ?, ?, ?) '
            .. 'ON DUPLICATE KEY UPDATE character_name = VALUES(character_name), skills = VALUES(skills), '
            .. 'skill_data = VALUES(skill_data), breed = VALUES(breed), notes = VALUES(notes), updated_by = VALUES(updated_by)',
            {
                profile.identifier,
                profile.characterName,
                json.encode(profile.skills),
                json.encode(profile.skillData),
                profile.breed,
                profile.notes,
                profile.updatedBy,
            }
        )
    end

    return profile
end

function K9DB.delete(identifier)
    K9DB.waitReady()
    cache[identifier] = nil
    if hasMysql then
        MySQL.query.await('DELETE FROM blue_k9_profiles WHERE identifier = ?', { identifier })
    end
end

CreateThread(function()
    if hasMysql then
        local ok, err = pcall(function()
            MySQL.query.await(CREATE_TABLE_SQL)

            -- Backward-compatible migration if table existed before `skill_data` was added
            local cols = MySQL.query.await("SHOW COLUMNS FROM blue_k9_profiles LIKE 'skill_data'") or {}
            if #cols == 0 then
                MySQL.query.await('ALTER TABLE blue_k9_profiles ADD COLUMN `skill_data` LONGTEXT DEFAULT NULL AFTER `skills`')
            end

            local rows = MySQL.query.await('SELECT identifier, character_name, skills, skill_data, breed, notes, updated_by, updated_at FROM blue_k9_profiles') or {}
            for i = 1, #rows do
                local row = rows[i]
                local rawSkills = decodeJson(row.skills)
                local rawData = decodeJson(row.skill_data)
                local normalizedData = BlueK9Logic.normalizeSkillData(rawData, rawSkills, Config.ScentCategories, Config.Skills.MaxSkills)
                cache[row.identifier] = {
                    identifier = row.identifier,
                    characterName = row.character_name or row.identifier,
                    skills = BlueK9Logic.listUnlockedSkills(normalizedData, Config.ScentCategories),
                    skillData = normalizedData,
                    breed = row.breed,
                    notes = row.notes,
                    updatedBy = row.updated_by,
                    updatedAt = row.updated_at,
                }
            end
        end)
        if not ok then
            print(('[blue_k9] Database init failed (%s) — running with in-memory K9 profiles.'):format(tostring(err)))
            hasMysql = false
        end
    else
        print('[blue_k9] oxmysql not started — K9 profiles will not persist across restarts.')
    end

    ready = true
end)
