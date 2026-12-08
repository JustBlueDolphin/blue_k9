# Changelog

All notable changes to `blue_k9` are documented in this file.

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
