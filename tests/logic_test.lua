-- Standalone unit tests for blue_k9 shared/logic.lua
-- Run with: lua tests/logic_test.lua

package.path = './?.lua;../?.lua;' .. package.path

-- Minimal vec3 stub so config.lua can be loaded outside FiveM
_G.vec3 = function(x, y, z)
    return { x = x, y = y, z = z }
end

dofile('config.lua')
dofile('shared/logic.lua')

local passed = 0
local failed = 0

local function assertTrue(cond, msg)
    if cond then
        passed = passed + 1
    else
        failed = failed + 1
        print('FAIL: ' .. tostring(msg))
    end
end

local function assertNear(actual, expected, eps, msg)
    eps = eps or 0.001
    if math.abs((actual or 0) - expected) <= eps then
        passed = passed + 1
    else
        failed = failed + 1
        print(('FAIL: %s (expected %.4f, got %.4f)'):format(tostring(msg), expected, actual or -999))
    end
end

-- 1. Color normalization (0-255 and 0-1)
local c255 = BlueK9Logic.normalizeColor({ 46, 224, 82 })
assertNear(c255.r, 46 / 255, 0.002, 'normalizeColor 0-255 red')
assertNear(c255.g, 224 / 255, 0.002, 'normalizeColor 0-255 green')
assertNear(c255.b, 82 / 255, 0.002, 'normalizeColor 0-255 blue')

local cFloat = BlueK9Logic.normalizeColor({ r = 0.2, g = 0.8, b = 0.4 })
assertNear(cFloat.r, 0.2, 0.001, 'normalizeColor 0-1 red')
assertNear(cFloat.g, 0.8, 0.001, 'normalizeColor 0-1 green')

-- 2. Threshold scaling: 1 bag of weed = NO smoke, 10 bags = strong green smoke
local oneBag = BlueK9Logic.evaluateInventory(
    { { name = 'weed_og-kush', count = 1 } },
    { 'weed' },
    Config.ScentCategories
)
assertTrue(#oneBag == 0, '1 bag of weed stays below threshold (no smoke)')

local threeBags = BlueK9Logic.evaluateInventory(
    { { name = 'weed_og-kush', count = 3 } },
    { 'weed' },
    Config.ScentCategories
)
assertTrue(#threeBags == 1 and threeBags[1].id == 'weed', '3 bags of weed triggers weed scent')
assertTrue(threeBags[1].intensity > 0.1 and threeBags[1].intensity < 0.3, '3 bags has low initial intensity')

local tenBags = BlueK9Logic.evaluateInventory(
    { { name = 'weed_og-kush', count = 10 } },
    { 'weed' },
    Config.ScentCategories
)
assertTrue(#tenBags == 1 and tenBags[1].intensity > threeBags[1].intensity, '10 bags of weed is stronger than 3 bags')

local twentyBags = BlueK9Logic.evaluateInventory(
    { { name = 'weed_og-kush', count = 20 } },
    { 'weed' },
    Config.ScentCategories
)
assertNear(twentyBags[1].intensity, 1.0, 0.001, '20 bags saturates at intensity 1.0')

-- 3. Excluded items (weed seeds & flashlights/knives) should NOT emit smoke
local seedsOnly = BlueK9Logic.evaluateInventory(
    { { name = 'weed_og-kush_seed', count = 50 }, { name = 'weed_nutrition', count = 20 } },
    { 'weed' },
    Config.ScentCategories
)
assertTrue(#seedsOnly == 0, 'excluded weed seeds/nutrition produce no smoke')

local flashlightOnly = BlueK9Logic.evaluateInventory(
    { { name = 'WEAPON_FLASHLIGHT', count = 1 }, { name = 'WEAPON_KNIFE', count = 1 }, { name = 'WEAPON_STUNGUN', count = 1 } },
    { 'firearms' },
    Config.ScentCategories
)
assertTrue(#flashlightOnly == 0, 'excluded melee/utility weapons produce no gunpowder smoke')

local pistolAndAmmo = BlueK9Logic.evaluateInventory(
    { { name = 'WEAPON_PISTOL', count = 1 }, { name = 'ammo-9', count = 50 } },
    { 'firearms' },
    Config.ScentCategories
)
assertTrue(#pistolAndAmmo == 1 and pistolAndAmmo[1].id == 'firearms', 'pistol + ammo triggers firearms scent')

-- 4. Multi-skill isolation: a K9 only trained in 'weed' does NOT smell firearms or money
local weedDogOnly = BlueK9Logic.evaluateInventory(
    { { name = 'WEAPON_ASSAULTRIFLE', count = 2 }, { name = 'black_money', count = 50000 } },
    { 'weed' },
    Config.ScentCategories
)
assertTrue(#weedDogOnly == 0, 'weed-only K9 does not detect guns or dirty money')

local dualDog = BlueK9Logic.evaluateInventory(
    { { name = 'weed_brick', count = 2 }, { name = 'WEAPON_ASSAULTRIFLE', count = 2 }, { name = 'black_money_1000', count = 10 } },
    { 'weed', 'firearms', 'money' },
    Config.ScentCategories,
    1.0,
    3
)
assertTrue(#dualDog == 3, 'multi-skilled K9 detects weed, firearms, and denominated dirty money simultaneously')

-- 5. Closed vehicle trunk dampening multiplier
local openTrunk = BlueK9Logic.evaluateInventory(
    { { name = 'weed_og-kush', count = 4 } },
    { 'weed' },
    Config.ScentCategories,
    1.0
)
local closedTrunk = BlueK9Logic.evaluateInventory(
    { { name = 'weed_og-kush', count = 4 } },
    { 'weed' },
    Config.ScentCategories,
    0.70
)
assertTrue(#openTrunk == 1, '4 bags in open trunk is detectable (score 4 >= 3)')
assertTrue(#closedTrunk == 0, '4 bags in closed trunk is muffled below threshold (4 * 0.70 = 2.8 < 3)')

-- 6. Merge hits (trunk + cabin/occupants)
local merged = BlueK9Logic.mergeHits({
    { { id = 'weed', intensity = 0.4 } },
    { { id = 'weed', intensity = 0.35 }, { id = 'firearms', intensity = 0.8 } },
}, 3)
assertTrue(#merged == 2, 'mergeHits combines duplicate categories and preserves distinct ones')
assertTrue(merged[1].id == 'firearms' and merged[2].id == 'weed', 'mergeHits sorts strongest first')
assertNear(merged[2].intensity, 0.75, 0.001, 'mergeHits sums intensities cleanly')

-- 7. VFX scale & alpha increase monotonically with intensity
local sLow, aLow = BlueK9Logic.computeVfxParams(0.2, Config.ScentCategories.weed, 1.0, 1.0)
local sHigh, aHigh = BlueK9Logic.computeVfxParams(0.95, Config.ScentCategories.weed, 1.0, 1.0)
assertTrue(sHigh > sLow, 'higher intensity produces larger smoke scale')
assertTrue(aHigh > aLow, 'higher intensity produces higher smoke alpha')

-- 8. Distance fade and trail freshness
assertNear(BlueK9Logic.distanceFactor(5.0, 20.0, 0.65), 1.0, 0.001, 'close target has full distance factor')
assertTrue(BlueK9Logic.distanceFactor(16.5, 20.0, 0.65) < 0.6, 'far target softens before max range')
assertNear(BlueK9Logic.distanceFactor(20.0, 20.0, 0.65), 0.0, 0.001, 'target at max range fades to 0')

assertNear(BlueK9Logic.trailFreshness(0, 180), 1.0, 0.001, 'brand new trail breadcrumb = 1.0 freshness')
assertNear(BlueK9Logic.trailFreshness(90, 180), 0.5, 0.001, 'half-life trail breadcrumb = 0.5 freshness')
assertNear(BlueK9Logic.trailFreshness(180, 180), 0.0, 0.001, 'expired trail breadcrumb = 0.0 freshness')

-- 9. Proportional cooldown & skill sanitization
assertTrue(BlueK9Logic.computeCooldown(15, 45, 30, true) == 10, 'proportional cooldown scales down on early stop')
assertTrue(BlueK9Logic.computeCooldown(15, 45, 30, false) == 30, 'non-proportional cooldown uses full value')

local cleanSkills = BlueK9Logic.sanitizeSkills({ 'weed', 'weed', 'invalid_cat', 'firearms', 'money', 'explosives' }, Config.ScentCategories, 3)
assertTrue(#cleanSkills == 3, 'sanitizeSkills deduplicates, drops invalid, and respects MaxSkills')

-- 10. Progression rank boundaries (maxLevel & computeLevelFromXp)
assertTrue(BlueK9Logic.maxLevel(Config.Progression) == 4, 'maxLevel returns 4 for default progression config')
assertTrue(BlueK9Logic.computeLevelFromXp(0, Config.Progression) == 1, '0 XP = Lv.1 Novice')
assertTrue(BlueK9Logic.computeLevelFromXp(99, Config.Progression) == 1, '99 XP = Lv.1 Novice')
assertTrue(BlueK9Logic.computeLevelFromXp(100, Config.Progression) == 2, '100 XP = Lv.2 Trained')
assertTrue(BlueK9Logic.computeLevelFromXp(249, Config.Progression) == 2, '249 XP = Lv.2 Trained')
assertTrue(BlueK9Logic.computeLevelFromXp(250, Config.Progression) == 3, '250 XP = Lv.3 Veteran')
assertTrue(BlueK9Logic.computeLevelFromXp(499, Config.Progression) == 3, '499 XP = Lv.3 Veteran')
assertTrue(BlueK9Logic.computeLevelFromXp(500, Config.Progression) == 4, '500 XP = Lv.4 Master')
assertTrue(BlueK9Logic.computeLevelFromXp(999, Config.Progression) == 4, '999 XP caps at Lv.4 Master')

-- 11. getSkillProgress across untrained, partial unlock, and all 4 ranks
local progUntrained0 = BlueK9Logic.getSkillProgress(nil, Config.Progression)
assertTrue(progUntrained0.unlocked == false and progUntrained0.level == 0 and progUntrained0.rankLabel == 'Untrained', 'nil entry reports Untrained Lv.0')
assertTrue(progUntrained0.unlockXp == 0 and progUntrained0.nextXp == 60 and progUntrained0.progressPct == 0, 'untrained 0 XP reports 0/60 (0%)')

local progUntrainedPartial = BlueK9Logic.getSkillProgress({ unlocked = false, unlockXp = 30 }, Config.Progression)
assertTrue(progUntrainedPartial.unlocked == false and progUntrainedPartial.level == 0, 'partial unlock entry remains locked Lv.0')
assertTrue(progUntrainedPartial.unlockXp == 30 and progUntrainedPartial.progressPct == 50, 'partial unlock 30/60 reports 50%')

local progLv1 = BlueK9Logic.getSkillProgress({ unlocked = true, xp = 0 }, Config.Progression)
assertTrue(progLv1.unlocked == true and progLv1.level == 1 and progLv1.rankLabel == 'Novice', '0 XP unlocked reports Lv.1 Novice')
assertNear(progLv1.thresholdMult, 1.15, 0.001, 'Lv.1 Novice thresholdMult = 1.15')
assertNear(progLv1.rangeBonus, 0.0, 0.001, 'Lv.1 Novice rangeBonus = 0.0')
assertTrue(progLv1.nextXp == 100 and progLv1.progressPct == 0, 'Lv.1 Novice nextXp = 100, progressPct = 0')

local progLv2 = BlueK9Logic.getSkillProgress({ unlocked = true, xp = 100 }, Config.Progression)
assertTrue(progLv2.level == 2 and progLv2.rankLabel == 'Trained', '100 XP reports Lv.2 Trained')
assertNear(progLv2.thresholdMult, 1.00, 0.001, 'Lv.2 Trained thresholdMult = 1.00')
assertNear(progLv2.rangeBonus, 2.0, 0.001, 'Lv.2 Trained rangeBonus = 2.0')
assertTrue(progLv2.nextXp == 250, 'Lv.2 Trained nextXp = 250')

local progLv3 = BlueK9Logic.getSkillProgress({ unlocked = true, xp = 250 }, Config.Progression)
assertTrue(progLv3.level == 3 and progLv3.rankLabel == 'Veteran', '250 XP reports Lv.3 Veteran')
assertNear(progLv3.thresholdMult, 0.80, 0.001, 'Lv.3 Veteran thresholdMult = 0.80')
assertNear(progLv3.rangeBonus, 4.0, 0.001, 'Lv.3 Veteran rangeBonus = 4.0')
assertTrue(progLv3.nextXp == 500, 'Lv.3 Veteran nextXp = 500')

local progLv4 = BlueK9Logic.getSkillProgress({ unlocked = true, xp = 500 }, Config.Progression)
assertTrue(progLv4.level == 4 and progLv4.rankLabel == 'Master', '500 XP reports Lv.4 Master')
assertNear(progLv4.thresholdMult, 0.65, 0.001, 'Lv.4 Master thresholdMult = 0.65')
assertNear(progLv4.rangeBonus, 6.0, 0.001, 'Lv.4 Master rangeBonus = 6.0')
assertTrue(progLv4.progressPct == 100 and progLv4.nextXp == nil, 'Lv.4 Master has progressPct = 100 and nextXp = nil')

-- 12. normalizeSkillData: legacy migration, partial unlockXp preservation, and maxSkills enforcement
local migrated = BlueK9Logic.normalizeSkillData(
    {
        money = { unlocked = false, unlockXp = 25 },
        explosives = { unlocked = false, unlockXp = 0 },
        weed = { unlocked = true, xp = 120, unlockXp = 60 },
        invalid_cat = { unlocked = true, xp = 999 },
    },
    { 'firearms', 'hard_drugs', 'tracking' },
    Config.ScentCategories,
    3
)
local migratedUnlocked = BlueK9Logic.listUnlockedSkills(migrated, Config.ScentCategories)
assertTrue(#migratedUnlocked == 3, 'normalizeSkillData enforces maxSkills = 3 across raw and legacy skills')
assertTrue(migrated.weed and migrated.weed.unlocked == true and migrated.weed.xp == 120, 'normalizeSkillData preserves existing unlocked skill XP')
assertTrue(migrated.firearms and migrated.firearms.unlocked == true, 'normalizeSkillData migrates legacy skills array entries')
assertTrue(migrated.hard_drugs and migrated.hard_drugs.unlocked == true, 'normalizeSkillData migrates up to maxSkills cap')
assertTrue(migrated.tracking == nil, 'normalizeSkillData drops legacy skills beyond maxSkills cap')
assertTrue(migrated.money and migrated.money.unlocked == false and migrated.money.unlockXp == 25, 'normalizeSkillData preserves partial unlockXp')
assertTrue(migrated.explosives == nil and migrated.invalid_cat == nil, 'normalizeSkillData drops zero-progress and invalid entries')

-- 13. applySkillXp: learning via drills, field XP rejection when untrained, MaxSkills cap, drill cap, and field leveling
local trainData = {}
local fieldUntrained = BlueK9Logic.applySkillXp(trainData, 'weed', 15, false, Config.Progression, Config.ScentCategories, 3)
assertTrue(fieldUntrained.ok == false and fieldUntrained.reason == 'not_unlocked', 'applySkillXp rejects field XP on untrained skill')

local d1 = BlueK9Logic.applySkillXp(trainData, 'weed', 25, true, Config.Progression, Config.ScentCategories, 3)
assertTrue(d1.ok == true and d1.unlockedNow == false and d1.level == 0 and trainData.weed.unlockXp == 25, 'drill 1 adds 25/60 unlockXp')

local d2 = BlueK9Logic.applySkillXp(trainData, 'weed', 25, true, Config.Progression, Config.ScentCategories, 3)
assertTrue(d2.ok == true and d2.unlockedNow == false and d2.level == 0 and trainData.weed.unlockXp == 50, 'drill 2 adds 50/60 unlockXp')

local d3 = BlueK9Logic.applySkillXp(trainData, 'weed', 25, true, Config.Progression, Config.ScentCategories, 3)
assertTrue(d3.ok == true and d3.unlockedNow == true and d3.level == 1, 'drill 3 reaches >= 60 and unlocks Lv.1 Novice')
assertTrue(trainData.weed.unlocked == true and trainData.weed.xp == 0 and trainData.weed.unlockXp == 60, 'newly unlocked skill starts at 0 rank XP with capped unlockXp')

-- Respect MaxSkills cap when trying to learn a 4th skill
local cappedData = {
    weed = { unlocked = true, xp = 0, unlockXp = 60 },
    firearms = { unlocked = true, xp = 0, unlockXp = 60 },
    money = { unlocked = true, xp = 0, unlockXp = 60 },
}
local capRes = BlueK9Logic.applySkillXp(cappedData, 'hard_drugs', 25, true, Config.Progression, Config.ScentCategories, 3)
assertTrue(capRes.ok == false and capRes.reason == 'max_skills_reached', 'applySkillXp rejects learning a 4th skill when MaxSkills = 3')

-- Drills allowed up to MaxDrillLevel (2), rejected once Lv.2 is reached
local d4 = BlueK9Logic.applySkillXp(trainData, 'weed', 50, true, Config.Progression, Config.ScentCategories, 3)
assertTrue(d4.ok == true and d4.leveledUp == false and d4.level == 1 and trainData.weed.xp == 50, 'drill progresses Lv.1 skill toward Lv.2')

local d5 = BlueK9Logic.applySkillXp(trainData, 'weed', 50, true, Config.Progression, Config.ScentCategories, 3)
assertTrue(d5.ok == true and d5.leveledUp == true and d5.level == 2 and trainData.weed.xp == 100, 'drill levels skill up to Lv.2 (MaxDrillLevel)')

local dCap = BlueK9Logic.applySkillXp(trainData, 'weed', 25, true, Config.Progression, Config.ScentCategories, 3)
assertTrue(dCap.ok == false and dCap.reason == 'drill_cap_reached', 'applySkillXp rejects drills once MaxDrillLevel is reached')

-- Field XP levels skill from Lv.2 -> Lv.3 -> Lv.4 and caps at max_level
local fLv3 = BlueK9Logic.applySkillXp(trainData, 'weed', 150, false, Config.Progression, Config.ScentCategories, 3)
assertTrue(fLv3.ok == true and fLv3.leveledUp == true and fLv3.level == 3 and trainData.weed.xp == 250, 'field XP levels skill from Lv.2 to Lv.3 Veteran')

local fLv4 = BlueK9Logic.applySkillXp(trainData, 'weed', 300, false, Config.Progression, Config.ScentCategories, 3)
assertTrue(fLv4.ok == true and fLv4.leveledUp == true and fLv4.level == 4 and trainData.weed.xp == 500, 'field XP levels skill from Lv.3 to Lv.4 Master and caps XP at 500')

local fMax = BlueK9Logic.applySkillXp(trainData, 'weed', 15, false, Config.Progression, Config.ScentCategories, 3)
assertTrue(fMax.ok == false and fMax.reason == 'max_level', 'applySkillXp rejects further XP once max level is reached')

-- 14. evaluateInventory with skillData + Config.Progression (Novice vs Master nose sensitivity)
local masterSkillData = { weed = { unlocked = true, xp = 500, unlockXp = 60 } }
local noviceSkillData = { weed = { unlocked = true, xp = 0, unlockXp = 60 } }

local masterTwoBags = BlueK9Logic.evaluateInventory(
    { { name = 'weed_og-kush', count = 2 } },
    { 'weed' },
    Config.ScentCategories,
    1.0,
    3,
    masterSkillData,
    Config.Progression
)
assertTrue(#masterTwoBags == 1 and masterTwoBags[1].id == 'weed', 'Master K9 (0.65x threshold = 1.95) detects 2 bags of weed')

local noviceThreeBags = BlueK9Logic.evaluateInventory(
    { { name = 'weed_og-kush', count = 3 } },
    { 'weed' },
    Config.ScentCategories,
    1.0,
    3,
    noviceSkillData,
    Config.Progression
)
assertTrue(#noviceThreeBags == 0, 'Novice K9 (1.15x threshold = 3.45) does NOT detect 3 bags of weed')

local noviceFourBags = BlueK9Logic.evaluateInventory(
    { { name = 'weed_og-kush', count = 4 } },
    { 'weed' },
    Config.ScentCategories,
    1.0,
    3,
    noviceSkillData,
    Config.Progression
)
assertTrue(#noviceFourBags == 1 and noviceFourBags[1].id == 'weed', 'Novice K9 detects 4 bags of weed (4.0 >= 3.45)')

-- 15. Scent masking multiplier (category-specific, global, cap, dedupe, disabled)
local maskVacWeed = BlueK9Logic.computeMaskingMultiplier(
    { { name = 'vacuum_seal_bag', count = 1 } },
    'weed',
    Config.Masking
)
assertNear(maskVacWeed, 0.65, 0.001, 'vacuum_seal_bag reduces weed scent by 35% (0.65)')

local maskVacGuns = BlueK9Logic.computeMaskingMultiplier(
    { { name = 'vacuum_seal_bag', count = 1 } },
    'firearms',
    Config.Masking
)
assertNear(maskVacGuns, 1.0, 0.001, 'vacuum_seal_bag leaves firearms scent unmasked (1.0)')

local maskCologneGuns = BlueK9Logic.computeMaskingMultiplier(
    { { name = 'cologne', count = 1 } },
    'firearms',
    Config.Masking
)
assertNear(maskCologneGuns, 0.85, 0.001, 'global masking item cologne reduces firearms scent by 15% (0.85)')

local maskCologneMoney = BlueK9Logic.computeMaskingMultiplier(
    { { name = 'cologne', count = 1 } },
    'money',
    Config.Masking
)
assertNear(maskCologneMoney, 0.85, 0.001, 'global masking item cologne reduces money scent by 15% (0.85)')

local maskStackedCap = BlueK9Logic.computeMaskingMultiplier(
    {
        { name = 'vacuum_seal_bag', count = 1 },
        { name = 'coffee_beans', count = 1 },
        { name = 'bleach', count = 1 },
        { name = 'air_freshener', count = 1 },
        { name = 'cologne', count = 1 },
    },
    'weed',
    Config.Masking
)
assertNear(maskStackedCap, 0.35, 0.001, 'stacking multiple masking items caps at MaxReduction 0.65 (multiplier 0.35)')

local maskDuplicateStacks = BlueK9Logic.computeMaskingMultiplier(
    {
        { name = 'vacuum_seal_bag', count = 10 },
        { name = 'vacuum_seal_bag', count = 5 },
    },
    'weed',
    Config.Masking
)
assertNear(maskDuplicateStacks, 0.65, 0.001, 'duplicate stacks of the same masking item only count once')

local maskDisabled = BlueK9Logic.computeMaskingMultiplier(
    { { name = 'vacuum_seal_bag', count = 1 }, { name = 'cologne', count = 1 } },
    'weed',
    { Enabled = false, MaxReduction = 0.65, Items = Config.Masking.Items }
)
assertNear(maskDisabled, 1.0, 0.001, 'disabled masking returns neutral multiplier 1.0')

-- 16. Lingering / residual scent decay math
assertNear(BlueK9Logic.computeResidualScore(10.0, 0, 240, 0.60), 6.0, 0.001, 'residual score at age 0 equals peak * initialFactor')
assertNear(BlueK9Logic.computeResidualScore(10.0, 120, 240, 0.60), 3.0, 0.001, 'residual score at half duration equals peak * initialFactor * 0.5')
assertNear(BlueK9Logic.computeResidualScore(10.0, 240, 240, 0.60), 0.0, 0.001, 'residual score at exact duration expires to 0.0')
assertNear(BlueK9Logic.computeResidualScore(10.0, 300, 240, 0.60), 0.0, 0.001, 'residual score past duration stays 0.0')

-- 17. Weather modifiers (outdoor rain/thunder, indoor bypass, unknown weather)
local wRain = BlueK9Logic.getWeatherModifiers('RAIN', Config.Weather, false)
assertNear(wRain.scentMult, 0.72, 0.001, 'RAIN scentMult = 0.72')
assertNear(wRain.rangeMult, 0.80, 0.001, 'RAIN rangeMult = 0.80')
assertNear(wRain.trailLifetimeMult, 0.50, 0.001, 'RAIN trailLifetimeMult = 0.50')

local wThunder = BlueK9Logic.getWeatherModifiers('THUNDER', Config.Weather, false)
assertNear(wThunder.scentMult, 0.58, 0.001, 'THUNDER scentMult = 0.58')
assertNear(wThunder.rangeMult, 0.72, 0.001, 'THUNDER rangeMult = 0.72')
assertNear(wThunder.trailLifetimeMult, 0.35, 0.001, 'THUNDER trailLifetimeMult = 0.35')

local wThunderIndoors = BlueK9Logic.getWeatherModifiers('THUNDER', Config.Weather, true)
assertNear(wThunderIndoors.scentMult, 1.0, 0.001, 'indoor THUNDER bypasses scentMult penalty (1.0)')
assertNear(wThunderIndoors.rangeMult, 1.0, 0.001, 'indoor THUNDER bypasses rangeMult penalty (1.0)')
assertNear(wThunderIndoors.trailLifetimeMult, 1.0, 0.001, 'indoor THUNDER bypasses trailLifetimeMult penalty (1.0)')

local wUnknown = BlueK9Logic.getWeatherModifiers('SOLAR_ECLIPSE', Config.Weather, false)
assertNear(wUnknown.scentMult, 1.0, 0.001, 'unknown weather returns neutral scentMult 1.0')
assertNear(wUnknown.rangeMult, 1.0, 0.001, 'unknown weather returns neutral rangeMult 1.0')
assertNear(wUnknown.trailLifetimeMult, 1.0, 0.001, 'unknown weather returns neutral trailLifetimeMult 1.0')

-- 18. Apprehension / leg-latch rank scaling & cooldown floor
local appLv1 = BlueK9Logic.computeApprehensionParams(1, Config.Apprehension)
assertTrue(appLv1.cooldown == 20 and appLv1.tripDurationMs == 1500, 'Lv.1 apprehension has 20s cooldown and 1500ms trip')

local appLv4 = BlueK9Logic.computeApprehensionParams(4, Config.Apprehension)
assertTrue(appLv4.cooldown == 14 and appLv4.tripDurationMs == 2250, 'Lv.4 apprehension scales to 14s cooldown and 2250ms trip')

local appHigh = BlueK9Logic.computeApprehensionParams(12, Config.Apprehension)
assertTrue(appHigh.cooldown == 10, 'high-level apprehension respects MinCooldownSeconds (10s)')

-- 19. evaluateInventory integration: masking vs rank, GSR residual, apprehension non-smoke, fake training pouch
local maskedWeedInv = {
    { name = 'weed_og-kush', count = 5 },
    { name = 'vacuum_seal_bag', count = 1 },
    { name = 'coffee_beans', count = 1 },
}

local noviceMasked = BlueK9Logic.evaluateInventory(
    maskedWeedInv,
    { 'weed' },
    Config.ScentCategories,
    1.0,
    3,
    noviceSkillData,
    Config.Progression,
    Config.Masking
)
assertTrue(#noviceMasked == 0, 'Novice K9 (eff threshold 3.45) misses 5 masked weed bags (score 2.0)')

local masterMasked = BlueK9Logic.evaluateInventory(
    maskedWeedInv,
    { 'weed' },
    Config.ScentCategories,
    1.0,
    3,
    masterSkillData,
    Config.Progression,
    Config.Masking
)
assertTrue(#masterMasked == 1 and masterMasked[1].id == 'weed', 'Master K9 (eff threshold 1.95) catches 5 masked weed bags (score 2.0)')

local gsrOnly = BlueK9Logic.evaluateInventory(
    {},
    { 'firearms' },
    Config.ScentCategories,
    1.0,
    3,
    nil,
    nil,
    Config.Masking,
    { firearms = 6.0 }
)
assertTrue(#gsrOnly == 1 and gsrOnly[1].id == 'firearms', 'empty pockets with GSR residual { firearms = 6.0 } triggers firearms smoke')

local apprehensionOnly = BlueK9Logic.evaluateInventory(
    { { name = 'weed_brick', count = 5 }, { name = 'WEAPON_PISTOL', count = 2 }, { name = 'c4', count = 3 } },
    { 'apprehension' },
    Config.ScentCategories
)
assertTrue(#apprehensionOnly == 0, 'apprehension skill in activeSkills never emits contraband smoke')

local trainingDummyWeed = BlueK9Logic.evaluateInventory(
    { { name = 'k9_training_weed', count = 1 } },
    { 'weed' },
    Config.ScentCategories
)
assertTrue(#trainingDummyWeed == 1 and trainingDummyWeed[1].id == 'weed', 'fake training item k9_training_weed triggers weed smoke')

assertNear(BlueK9Logic.headingFromVector(0, 1), 0.0, 0.01, 'headingFromVector North (+Y) -> 0 deg')
assertNear(BlueK9Logic.headingFromVector(-1, 0), 90.0, 0.01, 'headingFromVector West (-X) -> 90 deg')
assertNear(BlueK9Logic.headingFromVector(0, -1), 180.0, 0.01, 'headingFromVector South (-Y) -> 180 deg')
assertNear(BlueK9Logic.headingFromVector(1, 0), 270.0, 0.01, 'headingFromVector East (+X) -> 270 deg')
assertNear(BlueK9Logic.headingFromVector(0, 0), 0.0, 0.01, 'headingFromVector zero vector -> 0 deg')

-- Rank-based scent size, visibility (alpha), duration, and trail memory scaling (Novice < Master)
local noviceProg = BlueK9Logic.getSkillProgress({ unlocked = true, xp = 0 }, Config.Progression)
local masterProg = BlueK9Logic.getSkillProgress({ unlocked = true, xp = 600 }, Config.Progression)
assertTrue(noviceProg.scaleMult < 1.0 and masterProg.scaleMult > 1.0, 'Novice scaleMult < 1.0 < Master scaleMult')
assertTrue(noviceProg.alphaMult < 1.0 and masterProg.alphaMult > 1.0, 'Novice alphaMult < 1.0 < Master alphaMult')
assertTrue(noviceProg.trailLifetimeMult < masterProg.trailLifetimeMult, 'Master smells older trails than Novice')

local novScale, novAlpha = BlueK9Logic.computeVfxParams(0.6, Config.ScentCategories.weed, 1.0, 1.0, noviceProg.scaleMult, noviceProg.alphaMult)
local masScale, masAlpha = BlueK9Logic.computeVfxParams(0.6, Config.ScentCategories.weed, 1.0, 1.0, masterProg.scaleMult, masterProg.alphaMult)
assertTrue(masScale > novScale * 1.5, 'Master smoke scale is significantly larger than Novice')
assertTrue(masAlpha > novAlpha * 1.5, 'Master smoke alpha is significantly more visible than Novice')

local novDur = BlueK9Logic.computeScentDuration(45, { 'weed' }, { weed = { unlocked = true, xp = 0 } }, Config.Progression)
local masDur = BlueK9Logic.computeScentDuration(45, { 'weed' }, { weed = { unlocked = true, xp = 600 } }, Config.Progression)
assertNear(novDur, 35, 0.01, 'Novice Scent Mode duration is 35s (45 - 10)')
assertNear(masDur, 70, 0.01, 'Master Scent Mode duration is 70s (45 + 25)')

print(('blue_k9 logic_test: %d passed, %d failed'):format(passed, failed))
if failed > 0 then
    os.exit(1)
end
