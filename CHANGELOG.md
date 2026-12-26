# Changelog

All notable changes to `blue_k9` are documented in this file.

## 1.1.9 (2026-12-26)

Repairs only: no new settings and no database changes.

- **Getting out of a vehicle as a K9**: the dog stands next to the door on its feet straight away. It no longer plays the game's exit animation for people, falls over or gets hurt. This also goes for police scripts that take the dog out of the vehicle.
- The dog stays in while the vehicle moves, with the message "Wait until the vehicle has stopped."
- Fixed: "Activate Scent Mode" in the `F6` menu had no icon.
- `tests/k9_ped_test.lua` now covers getting out as well.

**Made with AI** at JustBlueDolphin's request.

## 1.1.8 (2026-12-26)

One new optional setting (`Config.K9Ped.EnterVehicleMs`) and no database changes.

- **Getting into a vehicle as a K9**: a 4-second progress bar (`Config.K9Ped.EnterVehicleMs`), then the dog sits in the vehicle. Back seats first, then the front passenger seat. This goes for the `F6` menu, `ox_target` and a handler who puts the dog in.
- **The enter / exit key (`F`)** now does the same on a K9 ped, instead of the game's entry animation for people. It takes the vehicle in front of the dog, never a locked one or the driver's seat, and gets the dog out again. It does nothing while the dog is down on servers that set the `isDead` state.
- The dog stays where it is when the bar is cancelled or the vehicle drives off.
- Fixed: the sitting pose could be missing, on servers with `qbx_smallresources` or when the dog had left its last vehicle in another way than through this script.
- New test: `tests/k9_ped_test.lua`.

**Made with AI** at JustBlueDolphin's request.

## 1.1.7 (2026-12-26)

Repairs only: no new settings and no database changes.

- **Skills and XP**
  - `Config.Skills.Mode = 'all'`: the first find, drill or forgotten skill no longer cuts the dog down to a few smells, and no longer wipes XP in the saved profile. XP earned on a lent skill is kept for when the dog learns it.
  - Certifying a dog again, a dog picking its own skills, the `SetSkills` export and unlocking a skill with drills keep the XP the dog already has. A learned skill that is taken away still loses its XP.
  - The unlock message shows the real level instead of always "Lv.1".
- **Handler options** (Pet / Praise K9, Put K9 in / Take K9 out of Cruiser) never showed. They now follow `Config.Access`, like the server, and change with your job and duty.
- **Scent**
  - Items in a closed `ox_inventory` backpack are smelled again after the inventory has dropped that bag from memory.
  - The weather comes from the server when your weather script publishes it (`GlobalState.weather`).
  - Switching Scent Mode off and on quickly no longer leaves the old scan running next to the new one.
  - The server answers scans at the pace of `ScanIntervalMs`, however often a client asks.
- **Tracking**
  - A passenger no longer leaves the driver's scent on a car.
  - After a character switch the next character starts without the old one's trail.
  - Water washes a trail at most every 20 seconds, and never while sitting in a vehicle.
- **Apprehend**: a dead dog can no longer bite, nor a dog that is down on servers that set the `isDead` state.
- Praise and the cruiser options only work on authorized K9 players. Profile and drop ids from clients are checked.
- F6 and the Scent Mode key stay quiet for players who are not a K9, so other scripts can share the keys.
- Fixed an error at every start (a call to a function that no longer exists). Particle files are unloaded when the resource stops.
- Less work per tick: on-duty officers are listed once on Qbox, and the gunshot check sleeps unless you aim or fire.
- New tests: `tests/server_test.lua`.

**Made with AI** at JustBlueDolphin's request.

## 1.1.6 (2026-12-09)

- Added full **skill-rank scaling** across `Config.Progression.Levels` (`Lv.1 Novice` → `Lv.4 Master`) so progression visibly transforms a K9's nose:
  - **Smoke Size (`scaleMult`)**: `0.68x` smaller wisps at Novice up to `1.28x` bold plumes at Master (applies to contraband smoke and directional tracking streams).
  - **Smoke Visibility (`alphaMult`)**: `0.55x` fainter smoke at Novice up to `1.20x` most vivid/visible at Master.
  - **Scent Mode Duration (`durationBonus`)**: `35s` (`-10s`) at Novice up to `70s` (`+25s`) at Master via `BlueK9Logic.computeScentDuration`.
  - **Trail Memory (`trailLifetimeMult`)**: `0.75x` at Novice up to `1.50x` at Master so experienced tracking K9s can pick up much older footsteps and crime-scene trails.
- Displayed Scent Size / Visibility, Scent Mode Duration bonus, and Trail Memory inside the F6 K9 Skills detail view.

**Made with AI** at JustBlueDolphin's request.

## 1.1.5 (2026-12-09)

- Built a custom multi-effect **`blue_k9_scent.ypt`** particle pack in **Cfx.re Catalyst** for both **GTA V Legacy (Gen8)** (`stream/blue_k9_scent.ypt`) and **GTA V Enhanced (Gen9)** (`stream_enhanced/blue_k9_scent.ypt`), replacing GTA V's non-tintable `exp_grd_bzgas_smoke`.
- Added **6 distinct, RGB-tintable (`RGBCanTint = 1`) 2-layer particle styles** with 4 embedded procedural DXT5 textures (`k9_tex_cloud`, `k9_tex_wisp`, `k9_tex_spark`, `k9_tex_ring`) so every scent category has both a unique vivid color and a unique silhouette/motion:
  - `k9_scent_weed` (Emerald Green): Lush billowing herbal smoke + curling incense core.
  - `k9_scent_narcotics` (Neon Purple): Sharp rising chemical vapor + additive crystalline micro-sparkles.
  - `k9_scent_firearms` (Crimson Red): Tight rising gunsmoke + hot drifting gunpowder embers.
  - `k9_scent_money` (Gold): Low hovering mist + slow-drifting golden glints.
  - `k9_scent_explosives` (Orange): Fast turbulent cordite plume + energetic shooting crackle sparks.
  - `k9_scent_tracking` (Cyan): Directional sideways scent stream + velocity-aligned glowing air streaks oriented along the exact direction the tracked suspect was heading.
  - `k9_scent_smoke`: Default tintable fallback for custom server-added categories.
- Added travel-heading calculation (`BlueK9Logic.headingFromVector`) to `server/tracking.lua` and rotational alignment in `client/vfx.lua` so each tracking breadcrumb streams sideways toward the next point in the suspect's path.
- **RP-first K9 + Handler overhaul (dedicated K9 character & minimal commands):**
  - Removed built-in ped-swapping & breed selector UI (`client/k9_ped.lua`) for dedicated K9 characters whose approved ped is set via `illenium-appearance` / staff; dog actions, stamina, and cruiser hop-in/out now work natively on any `AllowedModels` K9 ped.
  - Removed player chat commands (`/k9`, `/k9scent`, `/k9ped`, `/k9decoy`, `/k9pickup`, `/k9track`, `/k9untrack`, `/k9bite`, `/k9testtrail`) — everything runs through keybinds (`G`, `F6`, optional Bark/Track/Apprehend binds), physical inventory items, and `ox_target`, keeping only `/k9cert` for supervisors/admins (plus supervisor `ox_target` on K9 players).
  - Added physical **`k9_scent_rag`** item + transparent `256x256` WebP icon (`install/images/k9_scent_rag.webp`) using base-game `prop_rag_01`: handlers drop the scent cloth and walk/run away to lay a directional tracking trail; K9s sniff the rag via `ox_target` to lock on and follow it.
  - Replaced thin-air menu drills with physical `ox_target` scent imprinting directly over placed training pouches and scent rags.
  - Added Handler ↔ K9 `ox_target` interactions: **Pet / Praise K9** (with Scent Mode cooldown recovery boost), **Put K9 in / Take K9 out of Cruiser**, **Supervisor: Certify K9**, and **K9: Hop In / Out of Vehicle**.
  - Added **Optional Dispatch Crime Scene Scent Hooks** (`Config.Tracking.CrimeScenes`, zero-dependency): auto-detects started dispatch resources (`blue_dispatch`, `ps-dispatch`, `cd_dispatch`, `rcore_dispatch`) plus `exports.blue_k9:RegisterCrimeScene` and `ExtraEvents` to capture suspects present at a crime scene for 5 minutes so arriving K9s can sniff the scene and track where the fleeing suspect(s) ran.
- Removed the sniff animation played when entering Scent Mode so K9 players can activate Scent Mode seamlessly without interrupting movement.
- Ensured float arithmetic on `SetParticleFxLoopedColour` and `SetParticleFxLoopedAlpha` in `client/vfx.lua`.

**Made with AI** at JustBlueDolphin's request.

## 1.1.4 (2026-12-08)

- Added **GTA V Enhanced (Gen9)** versions of all four placeable K9 training props and archetype definitions (`blue_k9_weed.ydr`, `blue_k9_narcotics.ydr`, `blue_k9_money.ydr`, `blue_k9_explosives.ydr`, `blue_k9_props.ytyp`) under `stream_enhanced/`, converted cleanly in strict mode (`--fail-on-error`) using Cfx.re's Alchemist so a single `blue_k9` resource works seamlessly on both Legacy (Gen8) and Enhanced (Gen9) clients.

**Made with AI** at JustBlueDolphin's request.

## 1.1.3 (2026-12-08)

- Added built-in support for the ONX K9 Dobermann addon ped (`onx_k9dobermann`) in `Config.K9Ped.AllowedModels` and `Config.K9Ped.Breeds`.
- Added automatic `IsModelInCdimage` filtering for `optional = true` K9 breeds so addon dog peds only appear in `/k9` when streamed on the server.

**Made with AI** at JustBlueDolphin's request.

## 1.1.2 (2026-12-08)

- Fixed duplicate `ox_target` registration warnings (`Warning: Replacing existing target option 'blue_k9:collectAid'`) on client startup by guarding `addModel` against firing twice when `ox_target` is already running and resetting only if `ox_target` stops.

**Made with AI** at JustBlueDolphin's request.

## 1.1.1 (2026-12-08)

- Rebuilt the backs of both placeable training pouches. The cannabis pouch has an overlapping green cuff and a snap-fastened belt loop. The narcotics pouch has two belt straps, a stitched crosspiece and a continuous fabric panel around the zipper.
- Added dedicated rear textures and retained the strap shapes in the distance models. [Rear close-up](docs/pouch-backs.webp)

**Made with AI** at JustBlueDolphin's request.

## 1.1.0 (2026-12-08)

- Added four placeable training aids matching the inventory artwork. The green and purple pouches, practice cash bundle and inert scent canister each have a textured 3D model, embedded collision and a distance LOD.
- Players can place an aid through its inventory Use action and retrieve it with `ox_target` or `/k9pickup`. Aids retain their item metadata and persist in their routing bucket across resource restarts.
- K9s can detect placed aids with their existing scent skills in Scent Mode. Server owners can configure the models and placement limit in `Config.TrainingProps`. Existing installations should update the four item definitions from `install/ox_inventory_items.lua`.

**Made with AI** at JustBlueDolphin's request.

## 1.0.0 (2026-12-08)

- Initial public release of `blue_k9`:
  - **K9-Only Colored Scent Smoke**: client-local PTFX scaled by item weights, thresholds, and saturation caps across Cannabis/Weed, Hard Narcotics, Firearms & Gunpowder, Currency & Dirty Money, and Explosives & Chemicals.
  - **Players, Vehicles & Ground Drops**: server-authoritative scanning of player pockets (plus `ox_inventory` containers/backpacks), vehicle trunks/gloveboxes/occupants (with closed-trunk dampening), and `ox_inventory` ground drops.
  - **K9 Skills & Training Progression**: learn scent categories via interactive training drills (`/k9`) and level up (`Novice` → `Trained` → `Veteran` → `Master`) with drills + anti-farm Field XP, improving nose sensitivity and range; persisted in MySQL (`blue_k9_profiles`) with supervisor `/k9cert` overrides.
  - **Timed / Toggleable Scent Mode**: configurable active duration, smooth ramp-up, proportional cooldown, optional screen effect, and minimal HUD.
  - **Human Scent Tracking**: server-side footstep breadcrumb trails, vehicle last-driver sniffing, `ox_target` / `/k9track` lock-on, and water trail washing.
  - **Lingering Residual Scent & GSR**: decaying odor after contraband is ditched/stashed (`ox_inventory` `swapItems` hook) plus gunshot residue on firearms, washable in water.
  - **Criminal Scent Masking Counterplay**: configurable masking items (`vacuum_seal_bag`, `coffee_beans`, `bleach`, `cologne`, `air_freshener`) capped by `MaxReduction`.
  - **Fake Training Pouches & Live Training Decoy Mode**: `/k9decoy` for training on real officer duty guns, plus paste-ready `ox_inventory` definitions and transparent `.webp` icons in `install/`.
  - **Weather Effects**: rain, thunder, snow, and blizzard dampening outdoors, bypassed indoors.
  - **Optional Apprehension / Leg-Latch Skill (`/k9bite`)**: trainable rank-scaled trip/slow with target anti-stunlock immunity.
  - **Optional Built-in K9 Ped & Dog Actions**: breed swapping with safe human appearance restore, sniff, bark/alert, sit, lay down, and vehicle entry.
  - **Version Control**: GitHub release version checking via `lib.versionCheck('JustBlueDolphin/blue_k9')` (`Config.VersionCheck`).
