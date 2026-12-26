# blue_k9

A configurable FiveM **Player Police K9** resource built for **dedicated player K9 + human handler RP**, featuring **custom multi-style RGB-tintable Scent Vision PTFX** (Legacy & Enhanced), **physical training pouches & scent rag**, **directional sideways human scent tracking**, **optional dispatch crime-scene hooks**, and **Handler ↔ K9 `ox_target` interactions** with minimal commands.

**Made with AI** at JustBlueDolphin's request. Gemini 4 Neon assisted with the original resource. Codex assisted with the placeable training aids, their 3D models and the inventory integration. The integrated resources (`ox_lib`, `ox_inventory`, `ox_target`, `oxmysql`, `qbx_core`, `qb-core`, `es_extended` and `illenium-appearance`) belong to their respective authors.

## Features

### Place a scent exercise

Use a cannabis pouch, narcotics pouch, practice cash bundle or inert scent canister from your `ox_inventory` while facing a level spot. Another player can search for it in Scent Mode with the matching K9 skill. The aid stays in that routing bucket until someone picks it up, including across resource restarts.

Collect an aid with **Pick up training aid** in `ox_target`. K9s can also target any placed pouch directly with **K9: Sniff & Train Scent** to physically imprint and train that specialty. One item moves between the inventory and the ground each time, retaining its metadata. Set `Config.TrainingProps.MaxPlaced` to change the server-wide limit (default 128). Placement uses OneSync. Each model has embedded textures, collision and two levels of detail (in both `stream/` for GTA V Legacy and `stream_enhanced/` for GTA V Enhanced / Gen9).

![Inventory artwork and rendered training props](docs/training-props.webp)

[View the backs of both training pouches up close](docs/pouch-backs.webp)

The installable release ZIP contains the compiled FiveM assets in `stream/`. Each editable Blender model includes its packed texture. [Blender source files](https://github.com/JustBlueDolphin/blue_k9/tree/v1.1.1/art)

### Scent Mode and other features

- **Custom Multi-Style Colored Scent Smoke (`blue_k9_scent.ypt`, K9-Only Vision)**:
  - Ships a custom Catalyst-built `blue_k9_scent.ypt` particle pack for both **GTA V Legacy (Gen8)** (`stream/`) and **GTA V Enhanced (Gen9)** (`stream_enhanced/`) with `RGBCanTint = 1` and 4 embedded DXT5 textures so **only the K9 in active Scent Mode** sees distinct scent styles and vivid colors:
    - **Cannabis / Weed** (`k9_scent_weed`, green): billowing rolling smoke + curling wisps
    - **Hard Narcotics** (`k9_scent_narcotics`, purple): rising chemical vapor + shimmering crystal sparkles
    - **Firearms & Gunpowder** (`k9_scent_firearms`, red): acrid gunsmoke + hot rising embers
    - **Currency & Dirty Money** (`k9_scent_money`, gold): low warm mist + drifting gold glints
    - **Explosives & Chemicals** (`k9_scent_explosives`, orange): fast turbulent cordite plume + shooting sparks
    - **Human Scent Tracking** (`k9_scent_tracking`, cyan): directional sideways scent stream + glowing wind streaks oriented along the suspect's travel heading
  - **Quantity & Threshold Scaling**: every scent category defines item weights, a `threshold` (below which zero smoke appears — e.g. 1 bag of weed = no smoke), and a `maxAmount` (where smoke scales up to full size & opacity).
- **Players, Vehicles, and Ground Drops**:
  - Sniffs nearby players' inventories (including optional `ox_inventory` backpacks/containers).
  - Sniffs nearby vehicles' **trunks**, **gloveboxes**, and **occupants** with configurable closed-trunk scent dampening (opening the trunk/doors releases stronger smoke).
  - Sniffs `ox_inventory` **ground drops** cleanly without modifying `ox_inventory`.
  - **Exploit-Safe Server Scanning**: all inventory checks, distance checks, routing-bucket checks, and timers run server-side; the client only receives normalized scent category intensities — never raw item names or exact counts.
- **Physical K9 Training & Progression (No Thin-Air Menu Drills)**:
  - Handlers place physical training pouches (`k9_training_weed`, `k9_training_narcotics`, `k9_training_money`, `k9_training_explosives`) on the ground, hide them in vehicle trunks, or carry them in their pockets (automatically smellable on on-duty LEOs without smelling their duty gun).
  - K9s imprint/learn scents by physically targeting a placed pouch or scent rag via `ox_target` (**K9: Sniff & Train Scent**), then level each specialty through 4 ranks — **Novice (Lv.1)** → **Trained (Lv.2)** → **Veteran (Lv.3)** → **Master (Lv.4)** — via training finds and live **Field XP** (persisted in MySQL `blue_k9_profiles`).
  - Higher ranks lower effective detection thresholds (`thresholdMult`, down to `0.65x` at Master) and extend detection/tracking range (`rangeBonus`, up to `+6.0m`).
  - Supports multiple acquisition modes via `Config.Skills.Mode` (`'learn'`, `'certified'`, `'self'`, `'both'`, `'all'`), optional skill forgetting (`AllowForgetSkill`), supervisor certification via `/k9cert` or `ox_target`, and a **Focus Filter** in `F6` to mute specific scents on busy scenes.
- **Timed (or Toggleable) Scent Mode**:
  - Toggle Scent Mode seamlessly with **`G`** (or `F6` menu) — no animation lock interrupting movement.
  - Configurable `'timed'` mode (e.g. 45s active + smooth ramp-up + cooldown, with optional proportional cooldown if turned off early) or `'toggle'` mode.
  - Optional subtle GTA timecycle filter and `ox_lib` HUD bar showing remaining time, active skills, and tracking lock.
- **Directional Human Scent Tracking, Scent Rag & Optional Dispatch Crime Scenes**:
  - Lightweight server-side footstep breadcrumb tracker (pauses in vehicles, records last driver on getaway cars, washes away in deep water) that records point-to-point travel headings so each cyan breadcrumb streams **sideways in the direction the suspect ran**.
  - Lock onto a fleeing suspect directly, sniff an abandoned getaway vehicle to pick up the driver's scent, sniff a handler's placed **`k9_scent_rag`** training cloth, or sniff a fresh ground trail (`ox_target`, `F6` menu, or optional `Track` keybind).
  - **Optional Dispatch Crime Scene Integration (`Config.Tracking.CrimeScenes`)**: zero-dependency auto-detection (`Dispatch = 'auto'`) for `blue_dispatch`, `ps-dispatch`, `cd_dispatch`, and `rcore_dispatch` (plus `exports.blue_k9:RegisterCrimeScene` and `ExtraEvents`). When a police alert fires, suspects in the immediate area are anchored for 5 minutes so arriving K9s can sniff the crime scene and follow where the suspect(s) fled. Set `Enabled = false` or `Dispatch = 'none'` to disable.
- **Lingering / Residual Scent & Gunshot Residue (GSR)**:
  - Contraband odors linger temporarily on players and inside vehicle trunks/gloveboxes after items are dropped or stashed (`Config.ResidualScent`), decaying linearly from `InitialFactor` to `0` over `DurationSeconds`.
  - Firing a non-excluded firearm leaves gunpowder residue (GSR) in the `firearms` category even after the weapon is tossed; swimming in deep water washes away lingering scent and GSR.
- **Criminal Counterplay / Scent Masking**:
  - Carrying configurable masking items (`vacuum_seal_bag`, `coffee_beans`, `bleach`, `cologne`, `air_freshener` in `Config.Masking`) reduces scent scores up to `MaxReduction` (`0.65` by default — never 100% undetectable).
- **Weather Effects**:
  - Outdoor weather (`Config.Weather`) dynamically scales scent intensity, detection range, and tracking trail lifetime (`RAIN`, `THUNDER`, `SNOW`, `BLIZZARD`), automatically bypassed indoors (`IgnoreIndoors = true`).
- **Apprehension / Leg-Latch Skill**:
  - Optional trainable `apprehension` discipline (`Config.Apprehension`) lets K9s lunge and latch onto fleeing suspects on foot via **`ox_target`** or optional keybind, causing a brief stumble/ragdoll and movement slow scaled by rank, with per-target immunity to prevent stunlocking.
- **Dedicated K9 Character Actions & Handler ↔ K9 `ox_target` RP**:
  - Built for dedicated K9 characters whose approved dog ped (e.g. `a_c_shepherd`, `a_c_rottweiler`, `a_c_husky`, `a_c_retriever`, `onx_k9dobermann`) is assigned via `illenium-appearance` / staff.
  - K9s get **Bark / Alert**, **Sniff**, **Sit**, **Lay Down**, **Infinite Stamina**, and **Cruiser Hop In / Out** with `F`, `F6` or `ox_target` (a short progress bar instead of an entry animation, back seats first).
  - On-duty LEO handlers targeting a K9 player get **Pet / Praise K9** (animation + shaves cooldown off Scent Mode), **Put K9 in / Take K9 Out of Cruiser**, and (for supervisors) **Supervisor: Certify K9**.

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

## Controls, Interactions & Supervisor Command

`blue_k9` intentionally keeps player chat commands out of RP — gameplay runs through keybinds, physical inventory items, and `ox_target`:

| Input / Command | Default | Description |
| --- | --- | --- |
| Keybind: Scent Mode | `G` | Toggle Scent Vision on / off |
| Keybind: K9 Menu | `F6` | Open Police K9 Unit menu (skills, focus filter, tracking, dog actions) |
| Enter / exit vehicle key, on a K9 ped | `F` | Get into the vehicle in front of the dog after a progress bar (`Config.K9Ped.EnterVehicleMs`), and out again next to the door once it has stopped. Back seats first, then the front passenger seat, never the driver's seat or a locked vehicle |
| Keybind: Bark / Alert | *(bindable)* | Signal a positive hit to your handler |
| Keybind: Track | *(bindable)* | Sniff crime scene or nearest ground scent trail |
| Keybind: Apprehension | *(bindable)* | Lunge / leg-latch onto a fleeing suspect on foot |
| `ox_target` (K9) | — | Hop in/out of cruiser, sniff suspect/vehicle/scent rag, apprehend, imprint on placed pouches |
| `ox_target` (Handler) | — | Pet/praise K9, put K9 in/out of cruiser, collect aids, supervisor certify K9 |
| `/k9cert` | — | Supervisor / Admin K9 Skill Certification menu |

All default keybinds and `/k9cert` can be changed or disabled in `config.lua`.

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
- `exports.blue_k9:RegisterCrimeScene(coords, label?, suspectSrc?, bucket?)` → `number? sceneId, number suspectCount`

### Client Exports
- `exports.blue_k9:IsScentModeActive()` → `boolean`
- `exports.blue_k9:ToggleScentMode(forceState?)`
- `exports.blue_k9:GetSkills()` → `string[]`
- `exports.blue_k9:IsK9Ped(ped?)` → `boolean`

## License

Source-Available No-Resale License — free to use on any FiveM server, modify, and share for free with attribution; **no reselling, paywalling, or paid re-distribution** (including Tebex / Cfx.re Asset Escrow). See [LICENSE](LICENSE).
