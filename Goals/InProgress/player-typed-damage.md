---
id: player-typed-damage
title: Player typed damage routing for status triggers
status: inprogress
priority: 48
complexity: 4
track: noita
depends: []
blocked-by: []
areas: [sim-rules]
runner: claude
group: health-damage-system
---

## Why

`CaveRun` player damage is untyped: each source deals its own HP amount (per-cell material rates, per-species bites and shots, explosions by radius, falls by distance) with no `DamageType` attached. Creatures already have a full typed damage pipeline using `DamageType` for status side-effects. The player should map each `DamageCause` to a `DamageType` so that status effects (burning, poisoned, stunned) can trigger from the correct damage type. **M4 scope is flat HP damage only** — no player `ResistanceProfile`, armor, or resistance multipliers (perks provide immunity; full profiles are M5).

## Scope

- Map each `DamageCause` → `DamageType` for status triggering only:
  - `fire` / `lava` → `DamageType.fire` (triggers burning)
  - `acid` → `DamageType.acid` (triggers poisoned)
  - `contact` / `fallDamage` / `fellBelowLimit` / `fallingIce` → `DamageType.physical` (no status)
  - `explosion` → `DamageType.explosive` (triggers stunned)
- Keep the per-source HP damage of `CaveRun` (`docs/interfaces/cave-world-and-cave-run.md`, Health and damage); no amount changes
- Fire immunity perk (`perkFireImmunity`) continues to block fire/lava/acid damage and status
- Explosion immunity perk (`perkExplosionImmunity`) blocks explosion damage and stunned
- All deterministic: same damage sequence = same health trajectory

## Acceptance

- `DamageCause.fire`/`lava` maps to `DamageType.fire`; `DamageCause.acid` maps to `DamageType.acid`; `DamageCause.contact`/`fallDamage`/etc. map to `DamageType.physical`; `DamageCause.explosion` maps to `DamageType.explosive`
- Player takes flat HP damage (unchanged amounts) — no resistance multipliers, no armor absorption
- Damage clamps health at 0; `causeOfDeath` set on death
- Deterministic replay test: identical damage sequence produces identical health timeline
- No presentation-layer mutation; all via `CaveRun` state

## Result

Added `DamageCause.damageType` (exhaustive switch, `DamageCause: CaseIterable`) and the derived read-only `CaveRun.lastDamageType`. Observation only: HP amounts, `damageProtectionTimer`, immunity gates, raw values, `SaveCodec`, `sessionDigest` and scenario fingerprints are unchanged. `PlayerDamageTypeTests` (18 tests) covers the mapping over `allCases`, every `advance` call site, protection window, immunities, lethal clamp, replay, save/restore and the digest. `docs/interfaces/cave-world-and-cave-run.md` documents the table and level-instance scope, and its false "CaveRun is not persisted" Save/Resume paragraph and the `sessionDigest` sentence are corrected.

Review: opus APPROVE (4 minor findings fixed, focused re-review APPROVE). Tester PASS: `PlayerDamageTypeTests` 18 passed, `checks.sh --quick` 2103 passed, warning-gate PASS. PO ACCEPT.

QA skipped: areas are sim-rules, the diff touches no AppleHost/, Noirpx.xcodeproj/, Sources/GamePresentation/ or .metal file, and reviewer APPROVE plus tester PASS give command evidence for every criterion. Showcase scenario: none, an internal read-only mapping with no visible effect (fingerprints did not move). Visual check not required.

Unverified: no test lands the player in fire on a single tick together with a fall (the same-tick gate is unchanged code with one test per half); `--full` runs only at delivery; no app launch; architect spec revision 1 was not re-reviewed; status triggering does not exist yet. `lastDamageType` is the latest hit only (blocked hits never reach it, it resets per level instance), so status triggering should hook the damage sink (follow-up goals player-status-effect-slots and player-status-hazard-mapping).