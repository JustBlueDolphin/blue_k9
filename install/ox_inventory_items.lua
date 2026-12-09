-- =============================================================================
-- blue_k9 — Optional ox_inventory Item Definitions
--
-- Paste the entries you want inside `return { ... }` in:
--   ox_inventory/data/items.lua
--
-- Copy the included WebP icons from `install/images/*.webp` into:
--   ox_inventory/web/images/
--
-- Notes:
--   1. Physical K9 Training Pouches let handlers hide scents on the ground,
--      in vehicle trunks, or in their own pockets without carrying real drugs.
--   2. K9 Scent Rag (`k9_scent_rag`) lets a handler drop a scent cloth and
--      walk/run away to lay a directional tracking trail for their K9 to follow.
--   3. Scent-masking counterplay items are optional; omit any item name your
--      server already defines in ox_inventory/data/items.lua.
-- =============================================================================

return {
    -- -------------------------------------------------------------------------
    -- Use a training aid to place one on the ground. Keep consume = 0:
    -- blue_k9 transfers the item after the prop is ready.
    -- Matched by Config.TrainingDecoy.DummyItems & Config.ScentCategories
    -- -------------------------------------------------------------------------
    ['k9_training_weed'] = {
        label = 'K9 Training Dummy (Cannabis)',
        weight = 100,
        stack = true,
        close = true,
        consume = 0,
        description = 'Harmless scented training pouch used for K9 cannabis detection exercises.',
        client = {
            image = 'k9_training_weed.webp',
            export = 'blue_k9.placeTrainingAid',
        },
    },

    ['k9_training_narcotics'] = {
        label = 'K9 Training Dummy (Narcotics)',
        weight = 100,
        stack = true,
        close = true,
        consume = 0,
        description = 'Harmless scented training pouch used for K9 narcotics detection exercises.',
        client = {
            image = 'k9_training_narcotics.webp',
            export = 'blue_k9.placeTrainingAid',
        },
    },

    ['k9_training_money'] = {
        label = 'K9 Training Dummy (Currency)',
        weight = 100,
        stack = true,
        close = true,
        consume = 0,
        description = 'Marked dummy currency bundle used for K9 cash detection exercises.',
        client = {
            image = 'k9_training_money.webp',
            export = 'blue_k9.placeTrainingAid',
        },
    },

    ['k9_training_explosives'] = {
        label = 'K9 Training Dummy (Explosives)',
        weight = 150,
        stack = true,
        close = true,
        consume = 0,
        description = 'Inert scent canister used for K9 explosives detection exercises.',
        client = {
            image = 'k9_training_explosives.webp',
            export = 'blue_k9.placeTrainingAid',
        },
    },

    ['k9_scent_rag'] = {
        label = 'K9 Scent Rag',
        weight = 80,
        stack = true,
        close = true,
        consume = 0,
        description = 'Scented cotton training cloth. Use to drop the rag and walk a human scent trail for a K9 to track.',
        client = {
            image = 'k9_scent_rag.webp',
            export = 'blue_k9.useScentRag',
        },
    },

    -- -------------------------------------------------------------------------
    -- Optional Criminal Scent-Masking Counterplay Items
    -- Matched by Config.Masking.Items (stacked reduction capped at MaxReduction)
    -- -------------------------------------------------------------------------
    ['vacuum_seal_bag'] = {
        label = 'Vacuum Seal Bag',
        weight = 50,
        stack = true,
        close = false,
        consume = 0,
        description = 'Airtight heat-sealed bag that dampens cannabis and narcotics odors (-35%).',
    },

    ['coffee_beans'] = {
        label = 'Bag of Coffee Beans',
        weight = 250,
        stack = true,
        close = false,
        consume = 0,
        description = 'Strongly roasted beans often used to mask cannabis and narcotics odors (-25%).',
    },

    ['bleach'] = {
        label = 'Bottle of Bleach',
        weight = 500,
        stack = true,
        close = false,
        consume = 0,
        description = 'Harsh chemical cleaner that dulls drug, firearm, and currency scents (-30%).',
    },

    ['cologne'] = {
        label = 'Bottle of Cologne',
        weight = 150,
        stack = true,
        close = false,
        consume = 0,
        description = 'Heavy fragrance that mildly masks all contraband scents (-15%).',
    },

    ['air_freshener'] = {
        label = 'Car Air Freshener',
        weight = 50,
        stack = true,
        close = false,
        consume = 0,
        description = 'Strong deodorizer that masks contraband odors across all categories (-20%).',
    },
}
