# Changelog

All notable changes to `blue_k9` are documented in this file.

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
