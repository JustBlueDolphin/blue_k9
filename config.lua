Config = {}

-- =============================================================================
-- Access, Jobs & Permissions
-- =============================================================================
Config.Access = {
    -- Framework detection: 'auto' | 'qbx' | 'qb' | 'esx' | 'standalone'
    Framework = 'auto',

    -- Inventory detection: 'auto' | 'ox' | 'qb' | 'esx'
    Inventory = 'auto',

    -- Allowed police/LEO job names (exact match). Empty table = rely on AllowedJobTypes or standalone ACE.
    AllowedJobs = {
        police = true,
        bcso = true,
        sasp = true,
        lspd = true,
        sheriff = true,
    },

    -- Qbox / QBCore job.type values that automatically count as LEO (e.g. 'leo').
    AllowedJobTypes = {
        leo = true,
    },

    -- Minimum job grade required to operate as a K9 officer (0 = any grade).
    MinGrade = 0,

    -- Require the officer to be on duty (when supported by framework).
    RequireOnDuty = true,

    -- Optional ACE permission that grants K9 access even without a matching job (useful for standalone servers).
    K9Ace = 'blue_k9.k9',

    -- Supervisors / trainers who can open /k9cert to certify K9 skills for officers.
    Supervisor = {
        -- ACE permission that always allows certifying K9s (admins / K9 command).
        AdminAce = 'group.admin',
        -- Minimum grade in an AllowedJob / AllowedJobType to certify K9s (set to false to restrict to AdminAce only).
        MinGrade = 3,
        -- Allow job bosses (isboss / grade_name == 'boss') to certify K9s regardless of MinGrade.
        AllowBoss = true,
    },
}

-- =============================================================================
-- Commands & Keybinds
-- =============================================================================
-- RP-first design: K9 gameplay uses keybinds, physical inventory items, and ox_target
-- instead of chat commands. Only supervisor/admin certification keeps a command.
Config.Commands = {
    -- Supervisor / admin K9 skill certification menu (also available via ox_target on a K9).
    Certify = 'k9cert',
}

Config.Keybinds = {
    -- Set any key to '' or false to disable the default bind.
    ScentMode = 'G',
    Menu = 'F6',
    BarkAlert = '',
    Apprehension = '',
    Track = '',
}

-- =============================================================================
-- K9 Skill / Learning & Certification System
-- =============================================================================
Config.Skills = {
    -- How a K9 unlocks scent categories:
    --   'learn'     = K9s must learn each scent via the Skills & Training menu (drills + field XP, saved in MySQL).
    --                 Supervisors can still certify/adjust levels in /k9cert.
    --   'certified' = Supervisors/admins unlock skills in /k9cert (saved in MySQL); K9s can still level them up if Progression.Enabled = true.
    --   'self'      = K9 officers can instantly pick their specialties in /k9 (up to MaxSkills, saved in MySQL).
    --   'both'      = Supervisors can certify skills AND K9s can learn/pick up to MaxSkills.
    --   'all'       = Every authorized K9 automatically has every enabled scent category unlocked.
    Mode = 'learn',

    -- Maximum number of scent skills a single K9 can hold (0 = unlimited).
    MaxSkills = 3,

    -- Skills granted automatically at Level 1 to a K9 with no saved profile yet (e.g. { 'weed' } or {}).
    DefaultSkills = {},

    -- Allow a K9 to unlearn / forget a trained skill from the Skills menu to free up a slot for another specialty.
    AllowForgetSkill = true,

    -- Allow a K9 with multiple skills to temporarily toggle individual skills on/off
    -- in /k9 to reduce smoke clutter while working a specific scene.
    AllowFocusFilter = true,
}

-- =============================================================================
-- K9 Skill Learning & Level Progression (Drills + Field XP)
-- =============================================================================
Config.Progression = {
    -- Enable XP & levels for K9 skills. If false, unlocked skills simply operate at standard 1.0 sensitivity.
    Enabled = true,

    -- Rank definitions. Level 0 = Untrained (cannot smell that category).
    --   xpRequired: cumulative XP needed to reach this level.
    --   thresholdMult: multiplier on the category's detection threshold (< 1.0 = sharper nose, smells smaller amounts!).
    --   rangeBonus: extra meters added to detection / tracking range at this rank.
    --   scaleMult: multiplier on scent smoke / trail size (< 1.0 = smaller wisps while learning, > 1.0 = larger plumes at Master).
    --   alphaMult: multiplier on smoke visibility/opacity (< 1.0 = fainter at Novice, > 1.0 = most visible at Master).
    --   durationBonus: seconds added to (or subtracted from) Scent Mode duration at this rank.
    --   trailLifetimeMult: multiplier on how old of a human scent trail the K9 can still smell.
    Levels = {
        [1] = { label = 'Novice',  xpRequired = 0,   thresholdMult = 1.15, rangeBonus = 0.0, scaleMult = 0.68, alphaMult = 0.55, durationBonus = -10, trailLifetimeMult = 0.75 },
        [2] = { label = 'Trained', xpRequired = 100, thresholdMult = 1.00, rangeBonus = 2.0, scaleMult = 0.86, alphaMult = 0.75, durationBonus = 0,   trailLifetimeMult = 1.00 },
        [3] = { label = 'Veteran', xpRequired = 250, thresholdMult = 0.80, rangeBonus = 4.0, scaleMult = 1.06, alphaMult = 0.95, durationBonus = 12,  trailLifetimeMult = 1.25 },
        [4] = { label = 'Master',  xpRequired = 500, thresholdMult = 0.65, rangeBonus = 6.0, scaleMult = 1.28, alphaMult = 1.20, durationBonus = 25,  trailLifetimeMult = 1.50 },
    },

    -- Physical Training Drills (performed via ox_target on placed training pouches / scent rags)
    Training = {
        -- XP needed from physical training-aid sniffing to initially unlock Lv.1 Novice (when Mode = 'learn' or 'both').
        UnlockXpRequired = 60,
        XpPerDrill = 25,

        -- Allow continuing physical training-aid drills on already-learned skills up to this level (0 = only unlocks Lv.1;
        -- higher levels are earned in the field or certified by a supervisor).
        MaxDrillLevel = 2,

        -- Cooldown (seconds) between physical training-aid imprinting drills.
        DrillCooldownSeconds = 12,

        -- Duration (ms) of the sniffing/imprinting progress bar over a placed training aid.
        DrillDurationMs = 5000,

        -- Require passing an ox_lib skillCheck during physical training-aid drills.
        UseSkillCheck = true,
        SkillCheckDifficulty = { 'easy', 'easy', 'medium' },

        -- Require being on a K9 dog ped to run physical scent training drills.
        RequireK9Ped = true,

        -- Optional designated kennel / training zones. Leave empty ({}) to allow training anywhere.
        -- Example: { { label = 'MRPD K9 Kennel', coords = vec3(452.0, -980.0, 30.7), radius = 15.0 } }
        Zones = {},
    },

    -- Live Field XP (awarded automatically when detecting real contraband / tracking suspects in Scent Mode)
    FieldXp = {
        Enabled = true,
        -- XP granted on a fresh contraband detection (player, vehicle, or drop).
        DetectionXp = 15,
        -- XP granted when locking onto a suspect or trail for tracking.
        TrackLockXp = 20,
        -- Anti-farm cooldown (seconds) before the same target (player/vehicle/drop) can award XP again.
        TargetCooldownSeconds = 300,
    },
}

-- =============================================================================
-- Scent Mode (Timed / Toggleable Nose Focus)
-- =============================================================================
Config.ScentMode = {
    -- 'timed'  = stays fully active for DurationSeconds, then enters CooldownSeconds.
    -- 'toggle' = stays active until manually toggled off (no timer, optional CooldownSeconds).
    Mode = 'timed',

    -- How long (seconds) Scent Mode stays active in 'timed' mode.
    DurationSeconds = 45,

    -- Smooth fade-in (seconds) while the K9 locks onto scents (0 = instant full strength).
    RampUpSeconds = 2.5,

    -- Cooldown (seconds) before Scent Mode can be activated again (0 = no cooldown).
    CooldownSeconds = 25,

    -- If true, ending Scent Mode early scales the cooldown down proportionally to time spent active.
    ProportionalCooldown = true,

    -- Require the player to currently be a K9 dog ped (from Config.K9Ped.AllowedModels) to use Scent Mode.
    -- Set to false if you want human handlers or custom non-dog peds to use Scent Mode too.
    RequireK9Ped = true,

    -- Detection ranges in meters.
    PlayerRange = 18.0,
    VehicleRange = 16.0,
    DropRange = 18.0,

    -- How often (ms) the client requests an updated server scan while Scent Mode is active.
    -- Lower = snappier updates, higher = less network/CPU work. 1200–2000ms is ideal.
    ScanIntervalMs = 1500,

    -- If true, K9 will ignore on-duty LEO players when sniffing contraband (prevents cops glowing from duty guns).
    IgnoreLeoPlayers = true,

    -- If true, inspects container items (e.g. ox_inventory backpacks / bags) inside inventories.
    ScanContainers = true,

    -- Scan players' pockets/inventories.
    ScanPlayers = true,

    -- Scan vehicles (trunk, glovebox, and occupants inside).
    ScanVehicles = true,

    -- Scan ground drops (ox_inventory drops).
    ScanDrops = true,

    -- Vehicle scent rules.
    Vehicles = {
        ScanTrunk = true,
        ScanGlovebox = true,
        ScanOccupants = true,
        -- Multiplier applied to trunk/glovebox scent intensity when vehicle doors & trunk are closed.
        -- Set to 1.0 to smell through closed trunks at full strength; 0.65 makes opening the trunk reveal stronger smoke.
        ClosedMultiplier = 0.70,
        -- Skip unoccupied ambient NPC traffic vehicles to avoid unnecessary inventory lookups.
        SkipAmbientTraffic = true,
        -- Max nearby vehicles checked per scan tick.
        MaxPerScan = 12,
    },

    -- Require unobstructed line-of-sight to see scent smoke (false recommended — dogs smell through doors & walls).
    RequireLineOfSight = false,

    -- Show a clean ox_lib HUD bar while Scent Mode is active (displays remaining time, skills, and active track).
    ShowHud = true,

    -- Position for the ox_lib textUI HUD ('top-center', 'left-center', 'right-center').
    HudPosition = 'top-center',

    -- Optional subtle GTA timecycle filter while Scent Mode is active.
    ScreenEffect = {
        Enabled = true,
        Modifier = 'hud_def_desat_cold_kill',
        Strength = 0.25,
    },
}

-- =============================================================================
-- Smoke Visuals (Client-Local PTFX — Only Visible to the K9 in Scent Mode)
-- =============================================================================
Config.Vfx = {
    -- Custom RGB-tintable upward scent smoke PTFX streamed by blue_k9 (Gen8 in stream/ & Gen9 in stream_enhanced/).
    DefaultPtfxAsset = 'blue_k9_scent',
    DefaultPtfxName = 'k9_scent_smoke',

    -- Maximum simultaneous smoke emitters active on this client (protects GTA's PTFX pool).
    MaxActiveParticles = 40,

    -- Max distinct scent colors shown at once on a single player/vehicle/drop (sorted strongest first).
    MaxCategoriesPerTarget = 3,

    -- Distance fade: scent smoke softens between FadeStartFraction * Range and 100% Range.
    FadeStartFraction = 0.65,

    -- Player bone to attach scent smoke to (24818 = SKEL_Spine3 / upper torso).
    PlayerBone = 24818,

    -- Small local offsets when a target emits multiple scent categories at once so colors don't overlap into one blob.
    MultiCategoryOffsets = {
        vec3(0.0, 0.0, 0.12),
        vec3(0.24, 0.04, 0.20),
        vec3(-0.24, -0.04, 0.05),
    },
}

-- =============================================================================
-- Scent Categories (Fully Configurable!)
--
-- How scoring & scaling works:
--   1. Every matching item adds (itemCount * weight) to the category's score.
--   2. If score < threshold  -> NO smoke is shown (e.g. 1 bag of weed with threshold = 3 -> invisible).
--   3. If score >= threshold -> smoke appears, scaling smoothly from minScale/minAlpha (at threshold)
--      up to maxScale/maxAlpha (at maxAmount and above).
--
-- Color format:
--   Accepts either 0–255 RGB ({ 45, 220, 80 }) or 0.0–1.0 RGB ({ r = 0.18, g = 0.86, b = 0.31 }).
-- =============================================================================
Config.ScentCategories = {
    weed = {
        label = 'Cannabis / Weed',
        description = 'Detects marijuana bags, bricks, joints, and cannabis products.',
        icon = 'fas fa-cannabis',
        colorScheme = 'green',
        enabled = true,
        color = { 28, 235, 65 }, -- Vivid emerald green
        ptfx = { asset = 'blue_k9_scent', name = 'k9_scent_weed' },
        threshold = 3.0,         -- 1–2 bags = no smoke; 3+ bags = faint green wisp
        maxAmount = 15.0,        -- 15+ score = full green smoke plume
        minScale = 0.35,
        maxScale = 1.05,
        minAlpha = 0.42,
        maxAlpha = 0.95,
        -- Exact item names -> weight per item
        items = {
            joint = 0.6,
            weed_brick = 10.0,
            weed_baggy = 1.0,
            weed = 1.0,
            weed_ak47 = 1.0,
            weed_skunk = 1.0,
            weed_amnesia = 1.0,
            ['weed_og-kush'] = 1.0,
            ['weed_white-widow'] = 1.0,
            ['weed_purple-haze'] = 1.0,
            marijuana = 1.0,
            k9_training_weed = 8.0,
        },
        -- Prefix/pattern fallbacks (case-insensitive) for any custom weed items
        patterns = {
            { prefix = 'weed_', weight = 1.0 },
        },
        -- Exclude items that match a prefix above but shouldn't trigger strong cannabis scent
        exclude = {
            weed_nutrition = true,
            weed_ak47_seed = true,
            weed_skunk_seed = true,
            weed_amnesia_seed = true,
            ['weed_og-kush_seed'] = true,
            ['weed_white-widow_seed'] = true,
            ['weed_purple-haze_seed'] = true,
        },
    },

    hard_drugs = {
        label = 'Hard Narcotics',
        description = 'Detects cocaine, crack, meth, oxy, ecstasy, and synthetic narcotics.',
        icon = 'fas fa-pills',
        colorScheme = 'violet',
        enabled = true,
        color = { 205, 45, 255 }, -- Vivid neon purple / violet
        ptfx = { asset = 'blue_k9_scent', name = 'k9_scent_narcotics' },
        threshold = 2.0,
        maxAmount = 14.0,
        minScale = 0.35,
        maxScale = 1.05,
        minAlpha = 0.45,
        maxAlpha = 0.95,
        items = {
            cokebaggy = 1.2,
            coke = 1.2,
            cocaine = 1.2,
            coke_small_brick = 6.0,
            coke_brick = 12.0,
            crack_baggy = 1.2,
            crack = 1.2,
            meth = 1.5,
            meth_baggy = 1.5,
            oxy = 0.8,
            xtcbaggy = 1.0,
            heroin = 1.5,
            lsd = 0.8,
            k9_training_narcotics = 8.0,
        },
        patterns = {
            { prefix = 'coke_', weight = 1.2 },
            { prefix = 'meth_', weight = 1.5 },
        },
        exclude = {},
    },

    firearms = {
        label = 'Firearms & Gunpowder',
        description = 'Detects firearms, gunpowder residue, and live ammunition.',
        icon = 'fas fa-gun',
        colorScheme = 'red',
        enabled = true,
        color = { 250, 35, 35 }, -- Bright crimson red
        ptfx = { asset = 'blue_k9_scent', name = 'k9_scent_firearms' },
        threshold = 3.0,         -- A handful of loose rounds won't trigger; a gun or large ammo stash will
        maxAmount = 16.0,
        minScale = 0.35,
        maxScale = 1.05,
        minAlpha = 0.45,
        maxAlpha = 0.95,
        items = {
            gunpowder = 2.0,
        },
        patterns = {
            { prefix = 'weapon_', weight = 5.0 },
            { prefix = 'ammo-', weight = 0.06 },
            { prefix = 'ammo_', weight = 0.06 },
        },
        -- Exclude non-firearm melee/utility weapons so flashlights and knives don't smell like gunpowder
        exclude = {
            weapon_unarmed = true,
            weapon_dagger = true,
            weapon_bat = true,
            weapon_bottle = true,
            weapon_crowbar = true,
            weapon_flashlight = true,
            weapon_golfclub = true,
            weapon_hammer = true,
            weapon_hatchet = true,
            weapon_knuckle = true,
            weapon_knife = true,
            weapon_machete = true,
            weapon_switchblade = true,
            weapon_nightstick = true,
            weapon_wrench = true,
            weapon_battleaxe = true,
            weapon_poolcue = true,
            weapon_stone_hatchet = true,
            weapon_candycane = true,
            weapon_stungun = true,
            weapon_stungun_mp = true,
            weapon_fireextinguisher = true,
            weapon_petrolcan = true,
            weapon_hazardcan = true,
            weapon_fertilizercan = true,
            weapon_snowball = true,
            weapon_ball = true,
            weapon_parachute = true,
            weapon_briefcase = true,
            weapon_briefcase_02 = true,
            weapon_garbagebag = true,
            weapon_handcuffs = true,
            weapon_megaphone = true,
        },
    },

    money = {
        label = 'Currency & Dirty Money',
        description = 'Detects large stacks of dirty cash, marked bills, and currency.',
        icon = 'fas fa-money-bill-wave',
        colorScheme = 'yellow',
        enabled = true,
        color = { 255, 205, 25 }, -- Bright gold / yellow
        ptfx = { asset = 'blue_k9_scent', name = 'k9_scent_money' },
        threshold = 2500.0,       -- Small pocket change = none; $2,500+ dirty/bulk cash = faint gold smoke
        maxAmount = 25000.0,      -- $25,000+ = thick golden plume
        minScale = 0.35,
        maxScale = 1.00,
        minAlpha = 0.42,
        maxAlpha = 0.92,
        items = {
            black_money = 1.0,
            dirty_money = 1.0,
            markedbills = 1000.0,
            moneybag = 5000.0,
            -- Denominated dirty bills (for servers using bill items)
            black_money_1000 = 1000.0,
            black_money_500 = 500.0,
            black_money_100 = 100.0,
            black_money_50 = 50.0,
            black_money_20 = 20.0,
            black_money_10 = 10.0,
            black_money_5 = 5.0,
            black_money_1 = 1.0,
            -- Clean cash (weighted lower so everyday pocket money stays below threshold; set to 0 to ignore clean cash)
            money = 0.25,
            cash = 0.25,
            money_1000 = 250.0,
            money_500 = 125.0,
            money_100 = 25.0,
            money_50 = 12.5,
            money_20 = 5.0,
            money_10 = 2.5,
            money_5 = 1.25,
            money_1 = 0.25,
            k9_training_money = 12000.0,
        },
        patterns = {},
        exclude = {},
    },

    explosives = {
        label = 'Explosives & Chemicals',
        description = 'Detects C4, thermite, grenades, pipe bombs, and explosive compounds.',
        icon = 'fas fa-bomb',
        colorScheme = 'orange',
        enabled = true,
        color = { 255, 105, 15 }, -- Vivid safety orange
        ptfx = { asset = 'blue_k9_scent', name = 'k9_scent_explosives' },
        threshold = 1.0,
        maxAmount = 6.0,
        minScale = 0.40,
        maxScale = 1.15,
        minAlpha = 0.48,
        maxAlpha = 0.98,
        items = {
            thermite = 2.0,
            c4 = 3.0,
            explosive = 3.0,
            weapon_stickybomb = 3.0,
            weapon_grenade = 2.0,
            weapon_pipebomb = 2.5,
            weapon_proxmine = 3.0,
            weapon_molotov = 1.5,
            weapon_rpg = 4.0,
            weapon_hominglauncher = 4.0,
            weapon_grenadelauncher = 3.5,
            k9_training_explosives = 4.0,
        },
        patterns = {},
        exclude = {},
    },

    -- Special discipline for Human Scent Tracking / Trailing (see Config.Tracking below).
    tracking = {
        label = 'Human Scent Tracking',
        description = 'Follows human footstep scent trails and locks onto fleeing suspects.',
        icon = 'fas fa-shoe-prints',
        colorScheme = 'cyan',
        enabled = true,
        isTracking = true,
        color = { 30, 205, 255 }, -- Bright electric cyan
        ptfx = { asset = 'blue_k9_scent', name = 'k9_scent_tracking' },
        minScale = 0.25,
        maxScale = 0.62,
        minAlpha = 0.32,
        maxAlpha = 0.88,
    },

    -- Special trainable discipline for K9 Apprehension / Leg-Latch (see Config.Apprehension below).
    apprehension = {
        label = 'Apprehension / Leg-Latch',
        description = 'Allows the K9 to lunge and latch onto a fleeing suspect\'s leg to trip and slow them.',
        icon = 'fas fa-teeth-open',
        colorScheme = 'rose',
        enabled = true,
        isApprehension = true,
        color = { 244, 63, 94 },
    },
}

-- =============================================================================
-- Residual / Lingering Scent & Gunshot Residue (GSR)
-- =============================================================================
Config.ResidualScent = {
    Enabled = true,

    -- How long (seconds) a lingering scent remains detectable after contraband is dropped/stashed.
    DurationSeconds = 240,

    -- Fraction of the peak scent score that lingers immediately after ditching (decays linearly to 0).
    InitialFactor = 0.60,

    -- Also track lingering odor inside vehicle trunks/gloveboxes after contraband is removed.
    TrackVehicles = true,

    -- Swimming in deep water washes away lingering scent & GSR on a player.
    WaterClearsResidual = true,

    -- Firing a non-excluded firearm leaves gunpowder residue (GSR) in the 'firearms' category even after tossing the gun.
    GunshotResidue = {
        Enabled = true,
        Score = 8.0,
        DurationSeconds = 300,
    },
}

-- =============================================================================
-- Criminal Counterplay / Scent Masking Items
-- Carrying masking items reduces scent scores by a percentage (capped at MaxReduction
-- so Veteran/Master K9s can still catch large masked hauls).
-- =============================================================================
Config.Masking = {
    Enabled = true,

    -- Hard cap on total scent reduction (0.65 = at most 65% reduction; never 100% undetectable).
    MaxReduction = 0.65,

    -- Item name -> { reduction = 0.0..1.0, categories = { 'weed', ... } or nil for all categories }
    Items = {
        vacuum_seal_bag = { reduction = 0.35, categories = { 'weed', 'hard_drugs' } },
        coffee_beans = { reduction = 0.25, categories = { 'weed', 'hard_drugs' } },
        bleach = { reduction = 0.30, categories = { 'weed', 'hard_drugs', 'firearms', 'money' } },
        cologne = { reduction = 0.15 },
        air_freshener = { reduction = 0.20 },
    },
}

-- =============================================================================
-- Handler & Training Aids (Physical Items — No Commands Needed)
-- =============================================================================
Config.TrainingDecoy = {
    Enabled = true,

    -- If an on-duty LEO carries any DummyItems below in their pockets or bag,
    -- K9s automatically smell those training pouches (without smelling the officer's duty weapon).
    AlwaysSmellDummyItemsOnLeo = true,

    -- Fake training drug/contraband items (see install/ox_inventory_items.lua for ox_inventory entries).
    DummyItems = {
        k9_training_weed = true,
        k9_training_narcotics = true,
        k9_training_money = true,
        k9_training_explosives = true,
    },
}

-- Use these ox_inventory items to set physical training aids on the ground (picked up & sniffed via ox_target).
Config.TrainingProps = {
    Enabled = true,
    MaxPlaced = 128,
    Models = {
        k9_training_weed = 'blue_k9_weed',
        k9_training_narcotics = 'blue_k9_narcotics',
        k9_training_money = 'blue_k9_money',
        k9_training_explosives = 'blue_k9_explosives',
    },
    -- Maps each physical training aid item to the scent category a K9 can imprint/train by sniffing it.
    ItemCategories = {
        k9_training_weed = 'weed',
        k9_training_narcotics = 'hard_drugs',
        k9_training_money = 'money',
        k9_training_explosives = 'explosives',
    },
    -- Physical K9 Scent Rag item: handler uses it from inventory to drop a scent cloth on the ground
    -- and walk/run away to lay a directional tracking trail; K9 sniffs the rag via ox_target to lock on!
    ScentRag = {
        Enabled = true,
        Item = 'k9_scent_rag',
        Model = 'prop_rag_01',
        MaxRecordSeconds = 40,
        IdleStopSeconds = 6,
    },
}

-- =============================================================================
-- Handler <-> K9 RP Interactions (via ox_target)
-- =============================================================================
Config.Handler = {
    Enabled = true,
    -- Petting / praising a K9 shaves a few seconds off Scent Mode cooldown (morale boost!).
    PraiseCooldownReductionSeconds = 8,
    -- Per-K9 cooldown (seconds) between praise boosts.
    PraiseCooldownSeconds = 30,
    -- Allow an on-duty LEO handler to put a nearby K9 player into or take them out of a vehicle via ox_target.
    AllowVehicleAssist = true,
}

-- =============================================================================
-- Weather Effects on Scents & Tracking Trails
-- =============================================================================
Config.Weather = {
    Enabled = true,

    -- Skip outdoor weather penalties when the K9 is inside a building / MLO interior.
    IgnoreIndoors = true,

    -- Weather name -> multipliers (1.0 = normal, < 1.0 = weaker/shorter, > 1.0 = stronger/longer)
    Modifiers = {
        CLEAR = { scentMult = 1.00, rangeMult = 1.00, trailLifetimeMult = 1.00 },
        EXTRASUNNY = { scentMult = 1.00, rangeMult = 1.00, trailLifetimeMult = 0.95 },
        CLOUDS = { scentMult = 1.00, rangeMult = 1.00, trailLifetimeMult = 1.00 },
        OVERCAST = { scentMult = 1.02, rangeMult = 1.00, trailLifetimeMult = 1.05 },
        FOGGY = { scentMult = 1.05, rangeMult = 0.92, trailLifetimeMult = 1.10 },
        SMOG = { scentMult = 0.92, rangeMult = 0.92, trailLifetimeMult = 0.95 },
        CLEARING = { scentMult = 0.85, rangeMult = 0.90, trailLifetimeMult = 0.75 },
        RAIN = { scentMult = 0.72, rangeMult = 0.80, trailLifetimeMult = 0.50 },
        THUNDER = { scentMult = 0.58, rangeMult = 0.72, trailLifetimeMult = 0.35 },
        SNOW = { scentMult = 0.78, rangeMult = 0.85, trailLifetimeMult = 0.65 },
        SNOWLIGHT = { scentMult = 0.85, rangeMult = 0.90, trailLifetimeMult = 0.75 },
        BLIZZARD = { scentMult = 0.52, rangeMult = 0.68, trailLifetimeMult = 0.35 },
    },
}

-- =============================================================================
-- Optional Trainable K9 Apprehension / Leg-Latch Skill
-- =============================================================================
Config.Apprehension = {
    Enabled = true,

    -- Require the 'apprehension' skill unlocked in K9 Skills & Training.
    RequireSkill = true,

    -- Require being on a K9 dog ped to lunge/latch.
    RequireK9Ped = true,

    -- Maximum distance (meters) from K9 to a fleeing suspect on foot.
    MaxRange = 2.8,

    -- Base cooldown (seconds) between apprehensions (reduces by CooldownReductionPerLevel per rank above Lv.1).
    CooldownSeconds = 20,
    CooldownReductionPerLevel = 2,
    MinCooldownSeconds = 10,

    -- Target immunity (seconds) after being latched so multiple K9s cannot stunlock one suspect.
    TargetImmunitySeconds = 12,

    -- Brief stumble/ragdoll (ms) on latch (scales up by TripBonusPerLevelMs per rank above Lv.1).
    TripDurationMs = 1500,
    TripBonusPerLevelMs = 250,

    -- Brief movement slow applied after the suspect gets back up (ms, 0 to disable).
    SlowDurationMs = 4500,
    SlowMoveRate = 0.72,

    -- Optional small non-lethal bite damage (0 to disable damage completely).
    Damage = 5,

    -- Prevent latching onto on-duty LEO officers.
    IgnoreLeoTargets = true,

    -- Field XP awarded to the 'apprehension' skill on a successful latch.
    FieldXp = 25,

    -- Dog lunge/bite animation.
    Animation = {
        dict = 'creatures@rottweiler@melee@',
        clip = 'dog_takedown_from_back',
        duration = 1200,
        flag = 48,
    },
}

-- =============================================================================
-- Human Scent Tracking / Trailing
-- =============================================================================
Config.Tracking = {
    Enabled = true,

    -- Require the 'tracking' skill to see and lock onto human scent trails.
    RequireSkill = true,

    -- How often (ms) the server records a breadcrumb for moving players.
    RecordIntervalMs = 2500,

    -- Minimum distance (meters) a player must move before dropping the next breadcrumb.
    MinMoveDistance = 3.0,

    -- How long (seconds) breadcrumbs linger before fading out completely.
    TrailLifetimeSeconds = 180,

    -- Rolling maximum number of breadcrumbs stored per player.
    MaxPointsPerPlayer = 60,

    -- Distance (meters) within which the K9 can see breadcrumbs of a locked target.
    TrackViewRange = 40.0,

    -- When NOT locked onto a specific target, show faint nearby trails within this distance so the K9 can find a scent.
    ShowNearbyTrailsWhenUnlocked = true,
    PassiveTrailRange = 14.0,

    -- Distance (meters) within which the K9 can sniff a player or ground breadcrumb to lock onto their scent.
    LockDistance = 8.0,

    -- Pause breadcrumb recording while the player is inside a vehicle (resumes when they step out).
    PauseInVehicle = true,

    -- Entering deep water washes away/breaks the player's recent trail.
    WaterBreaksTrail = true,

    -- Ignore on-duty LEO officers' trails so police footsteps don't clutter scenes.
    IgnoreLeoTrails = true,

    -- Maximum number of breadcrumb smoke wisps spawned at once for tracking.
    MaxVisibleBreadcrumbs = 22,

    -- PTFX for ground trail breadcrumbs (defaults to Config.Vfx.DefaultPtfx* if nil).
    PtfxAsset = 'blue_k9_scent',
    PtfxName = 'k9_scent_tracking',

    -- Add ox_target options on players, vehicles, and scent rags for locking onto scent.
    UseOxTarget = true,

    -- Optional Crime Scene Dispatch Integration (works with zero dispatch scripts installed).
    -- Set Enabled = false to disable completely, or set Dispatch = 'none' to only use exports/ExtraEvents.
    CrimeScenes = {
        Enabled = true,
        -- 'auto' (hooks whichever supported dispatch resource is started), 'none' (export/ExtraEvents only),
        -- or a specific name: 'blue_dispatch', 'ps-dispatch', 'cd_dispatch', 'rcore_dispatch'.
        Dispatch = 'auto',
        -- Radius (meters) around the dispatch coordinates to capture suspects at the moment of the alert.
        CaptureRadius = 22.0,
        -- How long (seconds) the crime scene scent anchor & fleeing suspect trails remain trackable.
        LifetimeSeconds = 300,
        -- Radius (meters) within which a K9 on scene can sniff and lock onto the crime scene's suspect trail(s).
        SniffRadius = 14.0,
        -- Optional extra custom server event names from other dispatch/robbery scripts.
        ExtraEvents = {},
    },
}

-- =============================================================================
-- Dedicated K9 Ped Recognition, Stamina & Dog Actions
-- Dedicated K9 characters have their approved ped set via illenium-appearance / staff;
-- blue_k9 recognizes any AllowedModels ped and provides animations, stamina, and vehicle entry.
-- =============================================================================
Config.K9Ped = {
    -- Ped models recognized as K9 dogs (used for Scent Mode, actions, stamina, and vehicle entry).
    AllowedModels = {
        a_c_shepherd = true,
        a_c_rottweiler = true,
        a_c_husky = true,
        a_c_retriever = true,
        onx_k9dobermann = true,
        a_c_poodle = false,
        a_c_pug = false,
        a_c_westy = false,
    },

    -- Infinite stamina perk while playing as a K9 dog ped.
    InfiniteStamina = true,

    -- Length (ms) of the progress bar before a K9 is seated in a vehicle (rear seats first, no entry animation).
    EnterVehicleMs = 4000,

    -- Animations for K9 actions (works on large GTA dog skeletons: shepherd, rottweiler, husky, retriever).
    Animations = {
        sniff = {
            dict = 'creatures@rottweiler@amb@world_dog_barking@idle_a',
            clip = 'idle_b',
            flag = 1,
            duration = 2500,
        },
        bark = {
            dict = 'creatures@rottweiler@amb@world_dog_barking@idle_a',
            clip = 'idle_a',
            flag = 1,
            duration = 2200,
        },
        sit = {
            dict = 'creatures@rottweiler@amb@world_dog_sitting@base',
            clip = 'base',
            flag = 1,
        },
        lay = {
            dict = 'creatures@rottweiler@amb@sleep_in_kennel@',
            clip = 'sleep_in_kennel',
            flag = 1,
        },
        carSit = {
            dict = 'creatures@rottweiler@incar@',
            clip = 'sit',
            flag = 1,
        },
    },
}

-- =============================================================================
-- Version Check & Debug
-- =============================================================================
-- Check GitHub Releases on server startup via ox_lib's lib.versionCheck.
Config.VersionCheck = true

Config.Debug = false
