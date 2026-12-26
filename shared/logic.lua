-- Pure Lua shared logic for blue_k9 (scent scoring, intensity scaling, color normalization,
-- trail freshness math, skill validation). Kept free of FiveM natives so it can be unit-tested.

BlueK9Logic = {}

local function clamp(value, minVal, maxVal)
    if value < minVal then return minVal end
    if value > maxVal then return maxVal end
    return value
end

local function lerp(a, b, t)
    return a + (b - a) * t
end

---Normalize an RGB color table given in either 0–255 or 0.0–1.0 space into { r, g, b } floats (0.0–1.0).
---@param color table?
---@return { r: number, g: number, b: number }
function BlueK9Logic.normalizeColor(color)
    if type(color) ~= 'table' then
        return { r = 1.0, g = 1.0, b = 1.0 }
    end

    local r = tonumber(color.r or color[1]) or 1.0
    local g = tonumber(color.g or color[2]) or 1.0
    local b = tonumber(color.b or color[3]) or 1.0

    if r > 1.0 or g > 1.0 or b > 1.0 then
        r = r / 255.0
        g = g / 255.0
        b = b / 255.0
    end

    return {
        r = clamp(r, 0.0, 1.0),
        g = clamp(g, 0.0, 1.0),
        b = clamp(b, 0.0, 1.0),
    }
end

---Return a sorted list of enabled scent category IDs from a categories config table.
---@param categories table
---@return string[]
function BlueK9Logic.listEnabledCategories(categories)
    local ids = {}
    if type(categories) ~= 'table' then return ids end
    for id, cat in pairs(categories) do
        if type(id) == 'string' and type(cat) == 'table' and cat.enabled ~= false then
            ids[#ids + 1] = id
        end
    end
    table.sort(ids)
    return ids
end

---Validate and deduplicate a list of skill IDs against configured categories and maxSkills.
---@param skills any
---@param categories table
---@param maxSkills number?
---@return string[]
function BlueK9Logic.sanitizeSkills(skills, categories, maxSkills)
    local result = {}
    if type(skills) ~= 'table' or type(categories) ~= 'table' then
        return result
    end

    local limit = tonumber(maxSkills) or 0
    local seen = {}

    for i = 1, #skills do
        local id = skills[i]
        if type(id) == 'string' and not seen[id] then
            local cat = categories[id]
            if type(cat) == 'table' and cat.enabled ~= false then
                seen[id] = true
                result[#result + 1] = id
                if limit > 0 and #result >= limit then
                    break
                end
            end
        end
    end

    return result
end

---Check if a skill list (array or map) contains a given category ID.
---@param skills table?
---@param skillId string
---@return boolean
function BlueK9Logic.hasSkill(skills, skillId)
    if type(skills) ~= 'table' or type(skillId) ~= 'string' then
        return false
    end
    if skills[skillId] == true then
        return true
    end
    for i = 1, #skills do
        if skills[i] == skillId then
            return true
        end
    end
    return false
end

---Compute the per-item weight for a given item name within a scent category.
---Exact matches in cat.items take precedence over prefix matches in cat.patterns.
---Items in cat.exclude always return 0.
---@param itemName string
---@param category table
---@return number
function BlueK9Logic.getItemWeight(itemName, category)
    if type(itemName) ~= 'string' or type(category) ~= 'table' or category.isTracking or category.isApprehension then
        return 0.0
    end

    local lower = itemName:lower()

    if type(category.exclude) == 'table' then
        if category.exclude[itemName] == true or category.exclude[lower] == true then
            return 0.0
        end
    end

    if type(category.items) == 'table' then
        local exact = category.items[itemName]
        if exact == nil then
            exact = category.items[lower]
        end
        if exact ~= nil then
            local num = tonumber(exact) or 0.0
            return num > 0 and num or 0.0
        end
    end

    if type(category.patterns) == 'table' then
        for i = 1, #category.patterns do
            local rule = category.patterns[i]
            if type(rule) == 'table' and type(rule.prefix) == 'string' and rule.prefix ~= '' then
                local prefix = rule.prefix:lower()
                if lower:sub(1, #prefix) == prefix then
                    local weight = tonumber(rule.weight) or 0.0
                    return weight > 0 and weight or 0.0
                end
            end
        end
    end

    return 0.0
end

---Convert a raw category score into a normalized scent intensity (0.0 = below threshold / invisible, 0.01–1.0 = visible).
---@param score number
---@param category table
---@param thresholdMult number? Optional skill-level sensitivity multiplier (< 1.0 = sharper nose)
---@return number intensity
function BlueK9Logic.scoreToIntensity(score, category, thresholdMult)
    if type(category) ~= 'table' then return 0.0 end
    local s = tonumber(score) or 0.0
    local tMult = tonumber(thresholdMult)
    if not tMult or tMult <= 0 then tMult = 1.0 end

    local threshold = (tonumber(category.threshold) or 1.0) * tMult
    if threshold <= 0 then threshold = 0.001 end

    if s < threshold then
        return 0.0
    end

    local maxAmount = (tonumber(category.maxAmount) or (threshold * 5.0)) * tMult
    if maxAmount <= threshold then
        return 1.0
    end

    local ratio = clamp((s - threshold) / (maxAmount - threshold), 0.0, 1.0)
    -- Minimum visible intensity once threshold is met so it doesn't round to invisible at exact threshold
    return lerp(0.15, 1.0, ratio)
end

---Return the highest configured progression level.
---@param progressionCfg table?
---@return number
function BlueK9Logic.maxLevel(progressionCfg)
    local levels = progressionCfg and progressionCfg.Levels
    if type(levels) ~= 'table' then return 1 end
    local highest = 1
    for lvl in pairs(levels) do
        local n = tonumber(lvl)
        if n and n > highest then
            highest = n
        end
    end
    return highest
end

---Compute rank level (1..maxLevel) from cumulative XP for an unlocked skill.
---@param xp number
---@param progressionCfg table?
---@return number
function BlueK9Logic.computeLevelFromXp(xp, progressionCfg)
    if not progressionCfg or progressionCfg.Enabled == false then
        return 1
    end
    local levels = progressionCfg.Levels
    if type(levels) ~= 'table' then return 1 end

    local val = math.max(0, tonumber(xp) or 0)
    local bestLvl = 1
    local maxLvl = BlueK9Logic.maxLevel(progressionCfg)
    for lvl = 1, maxLvl do
        local def = levels[lvl]
        if type(def) == 'table' and val >= (tonumber(def.xpRequired) or 0) then
            bestLvl = lvl
        end
    end
    return bestLvl
end

---Return detailed progress info for a skill entry (suitable for both gameplay math and menu rendering).
---@param entry { unlocked?: boolean, xp?: number, unlockXp?: number }?
---@param progressionCfg table?
---@return table
function BlueK9Logic.getSkillProgress(entry, progressionCfg)
    local progEnabled = progressionCfg and progressionCfg.Enabled ~= false
    local unlockReq = progressionCfg and progressionCfg.Training and tonumber(progressionCfg.Training.UnlockXpRequired) or 60
    if unlockReq <= 0 then unlockReq = 1 end

    local unlocked = type(entry) == 'table' and entry.unlocked == true
    if not unlocked then
        local uxp = math.max(0, tonumber(entry and entry.unlockXp) or 0)
        local pct = math.floor(clamp((uxp / unlockReq) * 100, 0, 100) + 0.5)
        return {
            unlocked = false,
            level = 0,
            maxLevel = BlueK9Logic.maxLevel(progressionCfg),
            rankLabel = 'Untrained',
            xp = 0,
            nextXp = unlockReq,
            unlockXp = uxp,
            unlockRequired = unlockReq,
            progressPct = pct,
            thresholdMult = 1.0,
            rangeBonus = 0.0,
            scaleMult = 1.0,
            alphaMult = 1.0,
            durationBonus = 0,
            trailLifetimeMult = 1.0,
        }
    end

    local xp = math.max(0, tonumber(entry.xp) or 0)
    if not progEnabled then
        return {
            unlocked = true,
            level = 1,
            maxLevel = 1,
            rankLabel = 'Trained',
            xp = xp,
            nextXp = nil,
            unlockXp = unlockReq,
            unlockRequired = unlockReq,
            progressPct = 100,
            thresholdMult = 1.0,
            rangeBonus = 0.0,
            scaleMult = 1.0,
            alphaMult = 1.0,
            durationBonus = 0,
            trailLifetimeMult = 1.0,
        }
    end

    local levels = progressionCfg.Levels or {}
    local maxLvl = BlueK9Logic.maxLevel(progressionCfg)
    local lvl = BlueK9Logic.computeLevelFromXp(xp, progressionCfg)
    local curDef = levels[lvl] or {}
    local nextDef = levels[lvl + 1]

    local pct = 100
    local nextXp = nil
    if type(nextDef) == 'table' then
        local floorXp = tonumber(curDef.xpRequired) or 0
        nextXp = tonumber(nextDef.xpRequired) or (floorXp + 100)
        local span = math.max(1, nextXp - floorXp)
        pct = math.floor(clamp(((xp - floorXp) / span) * 100, 0, 100) + 0.5)
    end

    return {
        unlocked = true,
        level = lvl,
        maxLevel = maxLvl,
        rankLabel = curDef.label or ('Lv.' .. tostring(lvl)),
        xp = xp,
        nextXp = nextXp,
        unlockXp = unlockReq,
        unlockRequired = unlockReq,
        progressPct = pct,
        thresholdMult = tonumber(curDef.thresholdMult) or 1.0,
        rangeBonus = tonumber(curDef.rangeBonus) or 0.0,
        scaleMult = tonumber(curDef.scaleMult) or 1.0,
        alphaMult = tonumber(curDef.alphaMult) or 1.0,
        durationBonus = tonumber(curDef.durationBonus) or 0,
        trailLifetimeMult = tonumber(curDef.trailLifetimeMult) or 1.0,
    }
end

---Normalize saved skillData + optional legacy skill list into a clean map of `{ [catId] = { unlocked, xp, unlockXp } }`.
---@param rawSkillData table?
---@param legacySkills string[]?
---@param categories table
---@param maxSkills number?
---@return table
function BlueK9Logic.normalizeSkillData(rawSkillData, legacySkills, categories, maxSkills)
    local out = {}
    if type(categories) ~= 'table' then return out end

    local limit = tonumber(maxSkills) or 0
    local unlockedCount = 0

    local function allowUnlock()
        if limit <= 0 then return true end
        return unlockedCount < limit
    end

    local enabledIds = BlueK9Logic.listEnabledCategories(categories)
    local enabledSet = {}
    for i = 1, #enabledIds do
        enabledSet[enabledIds[i]] = true
    end

    if type(rawSkillData) == 'table' then
        for i = 1, #enabledIds do
            local id = enabledIds[i]
            local entry = rawSkillData[id]
            if type(entry) == 'table' then
                local wantUnlock = entry.unlocked == true
                if wantUnlock and allowUnlock() then
                    unlockedCount = unlockedCount + 1
                    out[id] = {
                        unlocked = true,
                        xp = math.max(0, math.floor(tonumber(entry.xp) or 0)),
                        unlockXp = math.max(0, math.floor(tonumber(entry.unlockXp) or 0)),
                    }
                else
                    local uxp = math.max(0, math.floor(tonumber(entry.unlockXp) or 0))
                    -- A locked skill can hold XP: Mode 'all' lends skills that were never learned.
                    local xp = math.max(0, math.floor(tonumber(entry.xp) or 0))
                    if uxp > 0 or xp > 0 then
                        out[id] = {
                            unlocked = false,
                            xp = xp,
                            unlockXp = uxp,
                        }
                    end
                end
            end
        end
    end

    if type(legacySkills) == 'table' then
        for i = 1, #legacySkills do
            local id = legacySkills[i]
            if type(id) == 'string' and enabledSet[id] then
                if not out[id] or not out[id].unlocked then
                    if allowUnlock() then
                        unlockedCount = unlockedCount + 1
                        out[id] = {
                            unlocked = true,
                            xp = out[id] and out[id].xp or 0,
                            unlockXp = out[id] and out[id].unlockXp or 0,
                        }
                    end
                end
            end
        end
    end

    return out
end

---Extract a sorted array of unlocked skill IDs from a normalized skillData map.
---@param skillData table?
---@param categories table
---@return string[]
function BlueK9Logic.listUnlockedSkills(skillData, categories)
    local ids = {}
    if type(skillData) ~= 'table' or type(categories) ~= 'table' then return ids end
    for id, entry in pairs(skillData) do
        local cat = categories[id]
        if type(cat) == 'table' and cat.enabled ~= false and type(entry) == 'table' and entry.unlocked == true then
            ids[#ids + 1] = id
        end
    end
    table.sort(ids)
    return ids
end

---Apply XP to a skill (either from a training drill or field detection). Mutates `skillData[catId]` in place.
---@param skillData table
---@param catId string
---@param xpGain number
---@param isDrill boolean
---@param progressionCfg table
---@param categories table
---@param maxSkills number?
---@return { ok: boolean, reason?: string, unlockedNow?: boolean, leveledUp?: boolean, level?: number, entry?: table }
function BlueK9Logic.applySkillXp(skillData, catId, xpGain, isDrill, progressionCfg, categories, maxSkills)
    local cat = type(categories) == 'table' and categories[catId] or nil
    if type(cat) ~= 'table' or cat.enabled == false then
        return { ok = false, reason = 'invalid_category' }
    end

    local gain = math.max(0, math.floor(tonumber(xpGain) or 0))
    if gain <= 0 then
        return { ok = false, reason = 'zero_xp' }
    end

    local entry = skillData[catId]
    if type(entry) ~= 'table' then
        entry = { unlocked = false, xp = 0, unlockXp = 0 }
    end

    local unlockReq = progressionCfg and progressionCfg.Training and tonumber(progressionCfg.Training.UnlockXpRequired) or 60
    if unlockReq <= 0 then unlockReq = 1 end

    if not entry.unlocked then
        if not isDrill then
            return { ok = false, reason = 'not_unlocked' }
        end

        local unlockedList = BlueK9Logic.listUnlockedSkills(skillData, categories)
        local limit = tonumber(maxSkills) or 0
        if limit > 0 and #unlockedList >= limit then
            return { ok = false, reason = 'max_skills_reached' }
        end

        entry.unlockXp = (tonumber(entry.unlockXp) or 0) + gain
        local unlockedNow = false
        if entry.unlockXp >= unlockReq then
            entry.unlocked = true
            entry.unlockXp = unlockReq
            unlockedNow = true
        end
        skillData[catId] = entry
        return {
            ok = true,
            unlockedNow = unlockedNow,
            leveledUp = false,
            level = unlockedNow and BlueK9Logic.computeLevelFromXp(entry.xp, progressionCfg) or 0,
            entry = entry,
        }
    end

    if progressionCfg and progressionCfg.Enabled == false then
        return { ok = false, reason = 'progression_disabled' }
    end

    local prevLevel = BlueK9Logic.computeLevelFromXp(entry.xp, progressionCfg)
    local maxLvl = BlueK9Logic.maxLevel(progressionCfg)
    if prevLevel >= maxLvl then
        return { ok = false, reason = 'max_level' }
    end

    if isDrill then
        local maxDrill = progressionCfg and progressionCfg.Training and tonumber(progressionCfg.Training.MaxDrillLevel)
        if maxDrill ~= nil and prevLevel >= maxDrill then
            return { ok = false, reason = 'drill_cap_reached' }
        end
    end

    entry.xp = (tonumber(entry.xp) or 0) + gain
    local newLevel = BlueK9Logic.computeLevelFromXp(entry.xp, progressionCfg)
    -- Cap XP cleanly at max level requirement
    local maxDef = progressionCfg and progressionCfg.Levels and progressionCfg.Levels[maxLvl]
    if type(maxDef) == 'table' and tonumber(maxDef.xpRequired) then
        entry.xp = math.min(entry.xp, tonumber(maxDef.xpRequired))
    end

    skillData[catId] = entry
    return {
        ok = true,
        unlockedNow = false,
        leveledUp = newLevel > prevLevel,
        level = newLevel,
        entry = entry,
    }
end

---Compute scent masking multiplier (1.0 = unmasked, down to 1.0 - MaxReduction) from masking items in an inventory.
---@param items table?
---@param categoryId string
---@param maskingCfg table?
---@return number
function BlueK9Logic.computeMaskingMultiplier(items, categoryId, maskingCfg)
    if type(items) ~= 'table' or type(maskingCfg) ~= 'table' or maskingCfg.Enabled == false then
        return 1.0
    end
    local rules = maskingCfg.Items
    if type(rules) ~= 'table' then return 1.0 end

    local maxRed = clamp(tonumber(maskingCfg.MaxReduction) or 0.65, 0.0, 0.95)
    local totalRed = 0.0
    local applied = {}

    for _, slot in pairs(items) do
        if type(slot) == 'table' and type(slot.name) == 'string' then
            local count = tonumber(slot.count or slot.amount) or 1
            if count > 0 then
                local lower = slot.name:lower()
                local rule = rules[slot.name] or rules[lower]
                if type(rule) == 'table' and not applied[lower] then
                    local matchesCat = true
                    if type(rule.categories) == 'table' and #rule.categories > 0 then
                        matchesCat = false
                        for i = 1, #rule.categories do
                            if rule.categories[i] == categoryId then
                                matchesCat = true
                                break
                            end
                        end
                    end
                    if matchesCat then
                        applied[lower] = true
                        totalRed = totalRed + math.max(0.0, tonumber(rule.reduction) or 0.0)
                    end
                end
            end
        end
    end

    return 1.0 - clamp(totalRed, 0.0, maxRed)
end

---Compute decayed lingering/residual scent score from a recorded peak score and age.
---@param peakScore number
---@param ageSeconds number
---@param durationSeconds number
---@param initialFactor number?
---@return number
function BlueK9Logic.computeResidualScore(peakScore, ageSeconds, durationSeconds, initialFactor)
    local peak = tonumber(peakScore) or 0.0
    if peak <= 0.0 then return 0.0 end
    local dur = tonumber(durationSeconds) or 240.0
    if dur <= 0.0 then return 0.0 end
    local age = tonumber(ageSeconds) or 0.0
    if age < 0.0 then age = 0.0 end
    if age >= dur then return 0.0 end

    local factor = clamp(tonumber(initialFactor) or 0.60, 0.0, 1.0)
    local decay = 1.0 - (age / dur)
    return peak * factor * decay
end

---Look up weather multipliers for scents, range, and trail lifetime. Returns 1.0s when indoors or disabled.
---@param weatherName string?
---@param weatherCfg table?
---@param isIndoors boolean?
---@return { scentMult: number, rangeMult: number, trailLifetimeMult: number }
function BlueK9Logic.getWeatherModifiers(weatherName, weatherCfg, isIndoors)
    local neutral = { scentMult = 1.0, rangeMult = 1.0, trailLifetimeMult = 1.0 }
    if type(weatherCfg) ~= 'table' or weatherCfg.Enabled == false then
        return neutral
    end
    if isIndoors and weatherCfg.IgnoreIndoors ~= false then
        return neutral
    end
    if type(weatherName) ~= 'string' or weatherName == '' then
        return neutral
    end

    local mods = weatherCfg.Modifiers
    local entry = type(mods) == 'table' and mods[weatherName:upper()] or nil
    if type(entry) ~= 'table' then
        return neutral
    end

    return {
        scentMult = clamp(tonumber(entry.scentMult) or 1.0, 0.1, 2.0),
        rangeMult = clamp(tonumber(entry.rangeMult) or 1.0, 0.25, 2.0),
        trailLifetimeMult = clamp(tonumber(entry.trailLifetimeMult) or 1.0, 0.15, 2.0),
    }
end

---Compute rank-scaled apprehension/leg-latch parameters.
---@param level number
---@param appCfg table?
---@return { cooldown: number, tripDurationMs: number, slowDurationMs: number, slowMoveRate: number, damage: number }
function BlueK9Logic.computeApprehensionParams(level, appCfg)
    local cfg = type(appCfg) == 'table' and appCfg or {}
    local lvl = math.max(1, math.floor(tonumber(level) or 1))
    local steps = lvl - 1

    local baseCd = tonumber(cfg.CooldownSeconds) or 20
    local cdStep = tonumber(cfg.CooldownReductionPerLevel) or 2
    local minCd = tonumber(cfg.MinCooldownSeconds) or 10
    local cooldown = math.max(minCd, baseCd - (steps * cdStep))

    local baseTrip = tonumber(cfg.TripDurationMs) or 1500
    local tripStep = tonumber(cfg.TripBonusPerLevelMs) or 250
    local tripDurationMs = math.floor(baseTrip + (steps * tripStep))

    return {
        cooldown = cooldown,
        tripDurationMs = tripDurationMs,
        slowDurationMs = math.max(0, math.floor(tonumber(cfg.SlowDurationMs) or 4500)),
        slowMoveRate = clamp(tonumber(cfg.SlowMoveRate) or 0.72, 0.35, 1.0),
        damage = math.max(0, math.floor(tonumber(cfg.Damage) or 0)),
    }
end

---Compute raw (pre-threshold) effective scores per active category for an inventory, applying multiplier and masking.
---@param items table?
---@param activeSkills string[]
---@param categories table
---@param multiplier number?
---@param maskingCfg table?
---@return table<string, number>
function BlueK9Logic.scoreInventoryRaw(items, activeSkills, categories, multiplier, maskingCfg)
    local scores = {}
    if type(items) ~= 'table' or type(activeSkills) ~= 'table' or type(categories) ~= 'table' then
        return scores
    end

    local mult = tonumber(multiplier)
    if mult == nil then mult = 1.0 end
    if mult <= 0.0 then return scores end

    local activeList = {}
    for i = 1, #activeSkills do
        local catId = activeSkills[i]
        local cat = categories[catId]
        if type(cat) == 'table' and cat.enabled ~= false and not cat.isTracking and not cat.isApprehension then
            activeList[#activeList + 1] = catId
            scores[catId] = 0.0
        end
    end

    if #activeList == 0 then return scores end

    for _, slot in pairs(items) do
        if type(slot) == 'table' and type(slot.name) == 'string' then
            local count = tonumber(slot.count or slot.amount) or 1
            if count > 0 then
                for i = 1, #activeList do
                    local catId = activeList[i]
                    local weight = BlueK9Logic.getItemWeight(slot.name, categories[catId])
                    if weight > 0 then
                        scores[catId] = scores[catId] + (count * weight)
                    end
                end
            end
        end
    end

    for i = 1, #activeList do
        local catId = activeList[i]
        if scores[catId] > 0.0 then
            local maskMult = BlueK9Logic.computeMaskingMultiplier(items, catId, maskingCfg)
            scores[catId] = scores[catId] * mult * maskMult
        end
    end

    return scores
end

---Evaluate a list of inventory items against a K9's active skill categories.
---`items` may be an array or slot-keyed map of `{ name = string, count = number }` (ox_inventory / qb / esx format).
---@param items table?
---@param activeSkills string[]
---@param categories table
---@param multiplier number? Optional dampening/boost multiplier (e.g. closed vehicle trunk * weather)
---@param maxCategories number? Optional cap on returned signatures (sorted strongest first)
---@param skillData table? Optional per-skill progression map (applies level thresholdMult)
---@param progressionCfg table? Optional Config.Progression table
---@param maskingCfg table? Optional Config.Masking table
---@param residualScores table<string, number>? Optional lingering/GSR scores per category
---@return { id: string, intensity: number }[]
function BlueK9Logic.evaluateInventory(items, activeSkills, categories, multiplier, maxCategories, skillData, progressionCfg, maskingCfg, residualScores)
    if type(activeSkills) ~= 'table' or type(categories) ~= 'table' then
        return {}
    end

    local mult = tonumber(multiplier)
    if mult == nil then mult = 1.0 end
    if mult <= 0.0 then return {} end

    local scores = BlueK9Logic.scoreInventoryRaw(items or {}, activeSkills, categories, mult, maskingCfg)

    local hits = {}
    for i = 1, #activeSkills do
        local catId = activeSkills[i]
        local cat = categories[catId]
        if type(cat) == 'table' and cat.enabled ~= false and not cat.isTracking and not cat.isApprehension then
            local liveScore = scores[catId] or 0.0
            local resScore = (type(residualScores) == 'table' and tonumber(residualScores[catId]) or 0.0) * mult
            local effectiveScore = math.max(liveScore, resScore)

            if effectiveScore > 0.0 then
                local thresholdMult = 1.0
                if type(skillData) == 'table' and type(progressionCfg) == 'table' and progressionCfg.Enabled ~= false then
                    local prog = BlueK9Logic.getSkillProgress(skillData[catId], progressionCfg)
                    if prog.unlocked then
                        thresholdMult = prog.thresholdMult
                    end
                end

                local intensity = BlueK9Logic.scoreToIntensity(effectiveScore, cat, thresholdMult)
                if intensity > 0.0 then
                    hits[#hits + 1] = {
                        id = catId,
                        intensity = math.floor(intensity * 1000 + 0.5) / 1000,
                    }
                end
            end
        end
    end

    table.sort(hits, function(a, b)
        if a.intensity ~= b.intensity then
            return a.intensity > b.intensity
        end
        return a.id < b.id
    end)

    local cap = tonumber(maxCategories) or 0
    if cap > 0 and #hits > cap then
        for i = #hits, cap + 1, -1 do
            hits[i] = nil
        end
    end

    return hits
end

---Merge multiple hit lists (e.g. vehicle trunk + glovebox + occupants) by summing intensities capped at 1.0.
---Better yet, use evaluateInventory on combined item tables when raw scores are available;
---this helper merges already-evaluated signature arrays cleanly.
---@param hitLists table[]
---@param maxCategories number?
---@return { id: string, intensity: number }[]
function BlueK9Logic.mergeHits(hitLists, maxCategories)
    local byId = {}
    if type(hitLists) ~= 'table' then return {} end

    for i = 1, #hitLists do
        local list = hitLists[i]
        if type(list) == 'table' then
            for j = 1, #list do
                local hit = list[j]
                if type(hit) == 'table' and type(hit.id) == 'string' then
                    local prev = byId[hit.id] or 0.0
                    byId[hit.id] = clamp(prev + (tonumber(hit.intensity) or 0.0), 0.0, 1.0)
                end
            end
        end
    end

    local merged = {}
    for id, intensity in pairs(byId) do
        if intensity > 0.0 then
            merged[#merged + 1] = {
                id = id,
                intensity = math.floor(intensity * 1000 + 0.5) / 1000,
            }
        end
    end

    table.sort(merged, function(a, b)
        if a.intensity ~= b.intensity then
            return a.intensity > b.intensity
        end
        return a.id < b.id
    end)

    local cap = tonumber(maxCategories) or 0
    if cap > 0 and #merged > cap then
        for i = #merged, cap + 1, -1 do
            merged[i] = nil
        end
    end

    return merged
end

---Compute effective Scent Mode duration (seconds) adjusted by the K9's highest active skill rank.
---@param baseDuration number
---@param skills string[]
---@param skillData table?
---@param progressionCfg table?
---@return number
function BlueK9Logic.computeScentDuration(baseDuration, skills, skillData, progressionCfg)
    local base = tonumber(baseDuration) or 0
    if base <= 0 then return 0 end
    if type(progressionCfg) ~= 'table' or progressionCfg.Enabled == false then
        return base
    end
    if type(skills) ~= 'table' or #skills == 0 or type(skillData) ~= 'table' then
        return base
    end

    local bestBonus = nil
    for i = 1, #skills do
        local id = skills[i]
        local prog = BlueK9Logic.getSkillProgress(skillData[id], progressionCfg)
        if prog.unlocked then
            local b = tonumber(prog.durationBonus) or 0
            if bestBonus == nil or b > bestBonus then
                bestBonus = b
            end
        end
    end

    if bestBonus == nil then return base end
    return math.max(10, math.floor(base + bestBonus + 0.5))
end

---Compute particle scale and alpha from a scent intensity (0..1), distance factor (0..1), ramp factor (0..1),
---and optional skill-rank scale & visibility multipliers.
---@param intensity number
---@param category table
---@param distanceFactor number? 1.0 when close, fading toward 0.0 at max range
---@param rampFactor number? 0.0..1.0 during Scent Mode ramp-up
---@param scaleMult number? Rank-based size multiplier (< 1.0 Novice, > 1.0 Master)
---@param alphaMult number? Rank-based opacity multiplier (< 1.0 fainter Novice, > 1.0 vivid Master)
---@return number scale, number alpha
function BlueK9Logic.computeVfxParams(intensity, category, distanceFactor, rampFactor, scaleMult, alphaMult)
    local t = clamp(tonumber(intensity) or 0.0, 0.0, 1.0)
    local distF = clamp(tonumber(distanceFactor) or 1.0, 0.0, 1.0)
    local rampF = clamp(tonumber(rampFactor) or 1.0, 0.0, 1.0)
    local rankScale = clamp(tonumber(scaleMult) or 1.0, 0.25, 2.5)
    local rankAlpha = clamp(tonumber(alphaMult) or 1.0, 0.20, 2.0)

    local minScale = tonumber(category and category.minScale) or 0.15
    local maxScale = tonumber(category and category.maxScale) or 0.58
    local minAlpha = tonumber(category and category.minAlpha) or 0.28
    local maxAlpha = tonumber(category and category.maxAlpha) or 0.84

    local effectiveT = t * rampF
    local scale = lerp(minScale, maxScale, effectiveT) * lerp(0.55, 1.0, distF) * rankScale
    local alpha = lerp(minAlpha, maxAlpha, effectiveT) * distF * rampF * rankAlpha

    return scale, clamp(alpha, 0.0, 1.0)
end

---Compute distance fade multiplier (1.0 up to fadeStartFraction * maxRange, then linearly down to 0.0 at maxRange).
---@param distance number
---@param maxRange number
---@param fadeStartFraction number?
---@return number
function BlueK9Logic.distanceFactor(distance, maxRange, fadeStartFraction)
    local maxR = tonumber(maxRange) or 18.0
    if maxR <= 0 then return 0.0 end
    local d = tonumber(distance) or 0.0
    if d >= maxR then return 0.0 end

    local startFrac = clamp(tonumber(fadeStartFraction) or 0.65, 0.0, 0.99)
    local startDist = maxR * startFrac
    if d <= startDist then return 1.0 end

    return clamp(1.0 - ((d - startDist) / (maxR - startDist)), 0.0, 1.0)
end

---Compute freshness (0.0 expired -> 1.0 brand new) for a tracking breadcrumb.
---@param ageSeconds number
---@param lifetimeSeconds number
---@return number
function BlueK9Logic.trailFreshness(ageSeconds, lifetimeSeconds)
    local life = tonumber(lifetimeSeconds) or 180.0
    if life <= 0 then return 0.0 end
    local age = tonumber(ageSeconds) or 0.0
    if age <= 0 then return 1.0 end
    if age >= life then return 0.0 end
    return 1.0 - (age / life)
end

---Compute proportional cooldown seconds when Scent Mode stops early.
---@param elapsedSeconds number
---@param durationSeconds number
---@param cooldownSeconds number
---@param proportional boolean
---@return number
function BlueK9Logic.computeCooldown(elapsedSeconds, durationSeconds, cooldownSeconds, proportional)
    local cd = tonumber(cooldownSeconds) or 0.0
    if cd <= 0 then return 0.0 end
    if not proportional then return cd end

    local dur = tonumber(durationSeconds) or 0.0
    if dur <= 0 then return cd end

    local frac = clamp((tonumber(elapsedSeconds) or 0.0) / dur, 0.15, 1.0)
    return math.ceil(cd * frac)
end

---Convert a 2D world direction vector (dx, dy) into a GTA V Z-heading in [0, 360).
---Matches GetEntityHeading / StartParticleFxLoopedAtCoord rotZ for effects emitting along local +Y:
---  North (0, 1) -> 0°, West (-1, 0) -> 90°, South (0, -1) -> 180°, East (1, 0) -> 270°.
---@param dx number
---@param dy number
---@return number
function BlueK9Logic.headingFromVector(dx, dy)
    local x = tonumber(dx) or 0.0
    local y = tonumber(dy) or 0.0
    if x == 0.0 and y == 0.0 then
        return 0.0
    end
    local deg = math.deg(math.atan(-x, y))
    if deg < 0.0 then
        deg = deg + 360.0
    end
    if deg >= 360.0 then
        deg = 0.0
    end
    return deg
end
