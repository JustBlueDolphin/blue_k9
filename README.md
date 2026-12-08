# blue_k9

A configurable FiveM **Player Police K9** resource that replaces generic text-alert K9 scripts with **client-local colored Scent Vision smoke**, **multi-discipline K9 skill certifications**, **timed Scent Mode**, **player / vehicle / ground-drop detection**, **human scent tracking trails**, and **optional built-in K9 ped & dog actions**.

**Made with AI** at JustBlueDolphin's request. Gemini 4 Neon assisted with the original resource. Codex assisted with the placeable training aids, their 3D models and the inventory integration. The integrated resources (`ox_lib`, `ox_inventory`, `ox_target`, `oxmysql`, `qbx_core`, `qb-core`, `es_extended` and `illenium-appearance`) belong to their respective authors.

## Features

### Place a scent exercise

Use a cannabis pouch, narcotics pouch, practice cash bundle or inert scent canister from your `ox_inventory` while facing a level spot. Another player can search for it in Scent Mode with the matching K9 skill. The aid stays in that routing bucket until someone picks it up, including across resource restarts.

Collect an aid with **Pick up training aid** in `ox_target` or by standing beside it and running `/k9pickup`. One item moves between the inventory and the ground each time, retaining its metadata. Set `Config.TrainingProps.MaxPlaced` to change the server-wide limit (default 128). Placement uses OneSync. Each model has embedded textures, collision and two levels of detail.

![Inventory artwork and rendered training props](docs/training-props.webp)

[View the backs of both training pouches up close](docs/pouch-backs.webp)

The installable release ZIP contains the compiled FiveM assets in `stream/`. Each editable Blender model includes its packed texture. [Blender source files](https://github.com/JustBlueDolphin/blue_k9/tree/v1.1.1/art)

### Scent Mode and other features

- **Colored Scent Smoke (K9-Only Vision)**:
  - Uses local non-networked GTA particle effects (`StartParticleFxLooped*`) so **only the K9 in active Scent Mode** sees colored scent plumes — suspects never see smoke coming off themselves.
  - **Quantity & Threshold Scaling**: every scent category defines item weights, a `threshold` (below which zero smoke appears — e.g. 1 bag of weed = no smoke), and a `maxAmount` (where smoke scales up to full size & opacity — e.g. 10–15 bags = large green plume).
  - **Multi-Category Support**: built-in configs for **Cannabis / Weed** (green), **Hard Narcotics** (purple), **Firearms & Gunpowder** (red), **Currency & Dirty Money** (gold), **Explosives & Chemicals** (orange), **Human Scent Tracking** (cyan), and trainable **Apprehension / Leg-Latch** — add, remove, or recolor any category in `config.lua`.
- **Players, Vehicles, and Ground Drops**:
  - Sniffs nearby players' inventories (including optional `ox_inventory` backpacks/containers).
  - Sniffs nearby vehicles' **trunks**, **gloveboxes**, and **occupants** with configurable closed-trunk scent dampening (opening the trunk/doors releases stronger smoke).
  - Sniffs `ox_inventory` **ground drops** cleanly without modifying `ox_inventory`.
  - **Exploit-Safe Server Scanning**: all inventory checks, distance checks, routing-bucket checks, and timers run server-side; the client only receives normalized scent category intensities — never raw item names or exact counts.
- **K9 Skills & Training Progression**:
  - Open `/k9` → **K9 Skills & Training** to learn new scent specialties through interactive sniffing drills (`ox_lib` progress bar + optional skill check) and track per-skill rank progress (persisted in MySQL `blue_k9_profiles`).
  - Level each learned specialty through 4 configurable ranks — **Novice (Lv.1)** → **Trained (Lv.2)** → **Veteran (Lv.3)** → **Master (Lv.4)** — by running training drills (up to `MaxDrillLevel`) and earning **Field XP** automatically from live contraband detections and scent-track locks (with per-target anti-farm cooldowns).
  - Higher ranks materially improve your K9's nose by lowering effective detection thresholds (`thresholdMult`, e.g. `1.15x` at Novice down to `0.65x` at Master) and extending detection/tracking range (`rangeBonus`, up to `+6.0m`).
  - Supports multiple acquisition modes via `Config.Skills.Mode` (`'learn'`, `'certified'`, `'self'`, `'both'`, `'all'`), optional skill forgetting (`AllowForgetSkill`) to respec within `MaxSkills`, supervisor overrides in `/k9cert`, and a **Focus Filter** to mute specific scents on busy scenes.
- **Timed (or Toggleable) Scent Mode**:
  - Enter Scent Mode via keybind (`G` by default), `/k9scent`, or `/k9`.
  - Configurable `'timed'` mode (e.g. 45s fully active + smooth ramp-up + cooldown, with optional proportional cooldown if turned off early) or `'toggle'` mode (stay on until turned off).
  - Optional subtle GTA timecycle filter and `ox_lib` HUD bar showing remaining time, active skills, and tracking lock.
- **Human Scent Tracking / Trailing**:
  - Lightweight server-side footstep breadcrumb tracker (pauses in vehicles, records last driver on getaway cars, optionally washes away in deep water).
  - Lock onto a fleeing suspect directly, sniff an abandoned getaway vehicle to pick up the driver's scent, or sniff fresh ground trails (`ox_target` + `/k9track` + `/k9` menu).
  - Breadcrumbs render as fading cyan smoke wisps from newest (brightest) to oldest (faintest).
- **Lingering / Residual Scent & Gunshot Residue (GSR)**:
  - Contraband odors linger temporarily on players and inside vehicle trunks/gloveboxes after items are dropped or stashed (`Config.ResidualScent`), decaying linearly from `InitialFactor` to `0` over `DurationSeconds`.
  - Firing a non-excluded firearm leaves gunpowder residue (GSR) in the `firearms` category even after the weapon is tossed.
  - Swimming in deep water washes away lingering scent and GSR when `WaterClearsResidual = true`.
- **Criminal Counterplay / Scent Masking**:
  - Carrying configurable masking items (`vacuum_seal_bag`, `coffee_beans`, `bleach`, `cologne`, `air_freshener` in `Config.Masking`) reduces scent scores by a category-specific or global percentage.
  - Stacked reductions are hard-capped at `MaxReduction` (`0.65` by default — never 100% undetectable) so Veteran and Master K9s with sharper thresholds can still catch large masked hauls.
- **Fake Training Drugs & Live Training Decoy Mode**:
  - Ready-to-paste `ox_inventory` dummy items (`k9_training_weed`, `k9_training_narcotics`, `k9_training_money`, `k9_training_explosives` in [install/ox_inventory_items.lua](install/ox_inventory_items.lua)) let handlers run detection exercises without carrying real contraband (even while `IgnoreLeoPlayers = true`), and include custom 3D placeable props for both **GTA V Legacy** (`stream/`) and **GTA V Enhanced / Gen9** (`stream_enhanced/`, converted with Cfx.re Alchemist).
  - Officers can toggle **Training Decoy** mode via `/k9decoy` (or `/k9`) so K9s can smell their real duty firearms and gear during live kennel or field exercises — no fake gun item required.
- **Weather Effects**:
  - Outdoor weather (`Config.Weather`) dynamically scales scent intensity, detection range, and tracking trail lifetime (e.g. `RAIN`, `THUNDER`, `SNOW`, `BLIZZARD` dampen scents and shorten trails).
  - Weather penalties are automatically bypassed when the K9 is inside a building / MLO interior (`IgnoreIndoors = true`).
- **Apprehension / Leg-Latch Skill**:
  - Optional trainable `apprehension` discipline (`Config.Apprehension`) lets K9s lunge and latch onto fleeing suspects on foot via `/k9bite` (or optional keybind), causing a brief stumble/ragdoll and short movement slow.
  - Cooldown (`20s` down to `MinCooldownSeconds = 10s`) and trip duration (`1500ms` up to `2250ms` at Lv.4) scale with skill rank, and per-target immunity (`TargetImmunitySeconds`) prevents multiple K9s from stunlocking a suspect.
- **Optional Built-in K9 Ped & Dog Actions**:
  - Toggle K9 ped form (German Shepherd, Rottweiler, Husky, Golden Retriever) with automatic human appearance snapshot & restore (`illenium-appearance`, `fivem-appearance`, or native fallback).
  - Includes **Sniff**, **Bark / Alert**, **Sit**, **Lay Down**, and **Enter / Exit Police Vehicle** actions.
  - Set `Config.K9Ped.Enabled = false` to disable the built-in ped/actions and pair `blue_k9` with any existing K9 ped script.

## Requirements

- **Required:** `ox_lib`
- **Recommended:** `oxmysql` (for persistent K9 certifications), `ox_inventory` (for player, trunk, glovebox, container & ground-drop scanning)
- **Frameworks (auto-detected):** `qbx_core`, `qb-core`, `es_extended`, or `standalone` (ACE permissions)
- **Optional:** `ox_target` (for targeting players/vehicles to lock scent trails), `illenium-appearance` / `fivem-appearance` (for built-in K9 ped appearance restore), `blue_keybinds` (unified keybind grouping)

## Installation

1. Place `blue_k9` into your server's `resources` folder (e.g. `resources/[blue]/blue_k9`).
2. Add `ensure blue_k9` to your `server.cfg` after `ox_lib`, `ox_inventory`, your framework (`qbx_core` / `qb-core` / `es_extended`), and `ox_target`.
3. Review `config.lua` to match your server's police jobs, item names, thresholds, smoke colors, and Scent Mode timers. If you keep your own config during an upgrade, copy in the new `Config.TrainingProps` section to enable placement.
4. *(Optional)* Copy the fake K9 training pouches and/or criminal scent-masking items from [install/ox_inventory_items.lua](install/ox_inventory_items.lua) into your `ox_inventory/data/items.lua`, and copy the included WebP icons from `install/images/*.webp` into `ox_inventory/web/images/`.
5. If you already installed the four training items before v1.1.0, update their definitions too. Each needs `consume = 0`, `close = true`, its existing WebP icon and `client.export = 'blue_k9.placeTrainingAid'`. Reload the inventory definitions at your next server restart.
6. Start your server — the `blue_k9_profiles` MySQL table is created automatically on startup.

## Commands & Default Keybinds

| Command | Default Key | Description |
| --- | --- | --- |
| `/k9` | `F6` | Open the main Police K9 Unit menu |
| `/k9scent` | `G` | Toggle Scent Mode on / off |
| `/k9cert` | — | Open the Supervisor / Admin K9 Skill Certification menu |
| `/k9track` | — | Sniff and lock onto the nearest suspect or ground scent trail |
| `/k9untrack` | — | Clear the active tracking lock |
| `/k9bite` | — | Lunge / leg-latch onto a fleeing suspect (requires `apprehension` skill) |
| `/k9decoy` | — | Toggle LEO Training Decoy mode so K9s can smell your real duty gear & training items |
| `/k9pickup` | — | Collect the nearest placed training aid |
| `/k9ped` | — | Toggle built-in K9 dog form (when `Config.K9Ped.Enabled = true`) |

All commands and default keybinds can be changed or disabled in `config.lua`.

## Configuration

### Skills & Acquisition Mode (`Config.Skills`)

Configure how K9 officers unlock and manage scent specialties in [config.lua](config.lua):

- `Config.Skills.Mode`:
  - `'learn'` *(default)* — K9s learn each scent via **K9 Skills & Training** drills (`/k9`) and level them up with drills + Field XP (saved in MySQL). Supervisors can still certify or adjust levels in `/k9cert`.
  - `'certified'` — Supervisors/admins unlock skills in `/k9cert`; K9s can still level up certified skills when `Config.Progression.Enabled = true`.
  - `'self'` — K9 officers can instantly pick their specialties in `/k9` (up to `MaxSkills`).
  - `'both'` — Supervisors can certify skills AND K9s can learn or self-pick up to `MaxSkills`.
  - `'all'` — Every authorized K9 automatically has every enabled scent category unlocked.
- `Config.Skills.MaxSkills` — Maximum simultaneous specialties a K9 can hold (`3` by default; `0` = unlimited).
- `Config.Skills.DefaultSkills` — Optional skills granted at Level 1 to new K9 profiles (e.g. `{ 'weed' }` or `{}`).
- `Config.Skills.AllowForgetSkill` — When `true` *(default)*, allows a K9 to unlearn a skill from **K9 Skills & Training** to free up a slot for another specialty.
- `Config.Skills.AllowFocusFilter` — Allows multi-skilled K9s to temporarily toggle individual scents on/off in `/k9`.

### Progression, Drills & Field XP (`Config.Progression`)

```lua
Config.Progression = {
    Enabled = true,
    Levels = {
        [1] = { label = 'Novice',  xpRequired = 0,   thresholdMult = 1.15, rangeBonus = 0.0 },
        [2] = { label = 'Trained', xpRequired = 100, thresholdMult = 1.00, rangeBonus = 2.0 },
        [3] = { label = 'Veteran', xpRequired = 250, thresholdMult = 0.80, rangeBonus = 4.0 },
        [4] = { label = 'Master',  xpRequired = 500, thresholdMult = 0.65, rangeBonus = 6.0 },
    },
    Training = {
        UnlockXpRequired = 60,
        XpPerDrill = 25,
        MaxDrillLevel = 2,          -- Drills can level up to Lv.2; Lv.3–4 earned via live Field XP
        DrillCooldownSeconds = 12,
        DrillDurationMs = 5000,
        UseSkillCheck = true,
        SkillCheckDifficulty = { 'easy', 'easy', 'medium' },
        RequireK9Ped = true,
        Zones = {},                 -- Optional kennel/training zones; empty = train anywhere
    },
    FieldXp = {
        Enabled = true,
        DetectionXp = 15,           -- XP on fresh contraband detection (player, vehicle, drop)
        TrackLockXp = 20,           -- XP on locking a suspect/vehicle/ground scent trail
        TargetCooldownSeconds = 300 -- Anti-farm cooldown per target
    },
}
```

- **Optional Training Zones**: add `{ label = 'MRPD K9 Kennel', coords = vec3(x, y, z), radius = 15.0 }` entries to `Config.Progression.Training.Zones` to restrict training drills to designated kennels. Leave `{}` to allow training anywhere.

### Customizing Scent Categories

Every scent category lives in `Config.ScentCategories` in [config.lua](config.lua):

```lua
weed = {
    label = 'Cannabis / Weed',
    icon = 'fas fa-cannabis',
    enabled = true,
    color = { 46, 224, 82 }, -- RGB 0–255 or 0.0–1.0
    threshold = 3.0,         -- Below 3.0 score = no smoke (e.g. 1–2 bags)
    maxAmount = 15.0,        -- 15+ score = full smoke scale & opacity
    minScale = 0.16,
    maxScale = 0.58,
    minAlpha = 0.30,
    maxAlpha = 0.82,
    items = {
        weed_og_kush = 1.0,
        weed_brick = 10.0,
        joint = 0.6,
    },
    patterns = {
        { prefix = 'weed_', weight = 1.0 },
    },
    exclude = {
        weed_nutrition = true,
    },
}
```

## Exports

### Server Exports
- `exports.blue_k9:GetSkills(srcOrIdentifier)` → `string[]`
- `exports.blue_k9:GetSkillData(srcOrIdentifier)` → `table` (`{ [categoryId] = { unlocked = boolean, xp = number, unlockXp = number } }`)
- `exports.blue_k9:HasSkill(srcOrIdentifier, skillId)` → `boolean`
- `exports.blue_k9:SetSkills(identifier, skills, updatedBy)` → `boolean`
- `exports.blue_k9:IsScentModeActive(src)` → `boolean`
- `exports.blue_k9:LockTrack(k9Src, targetSrc)` → `boolean`

### Client Exports
- `exports.blue_k9:IsScentModeActive()` → `boolean`
- `exports.blue_k9:ToggleScentMode(forceState?)`
- `exports.blue_k9:GetSkills()` → `string[]`
- `exports.blue_k9:IsK9Ped(ped?)` → `boolean`

## License

MIT — see [LICENSE](LICENSE).
