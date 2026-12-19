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

Added `DamageCause.damageType` (in `PlayerVitals.swift`, an exhaustive switch) and the derived read-only `CaveRun.lastDamageType`. Observation only: HP amounts, immunity gates, raw values, `SaveCodec`, `sessionDigest` and scenario fingerprints are unchanged. Two causes are new on main and got a judgement call, also recorded in the doc table: `creatureProjectile` maps to `.physical` (an untyped projectile hit, like a bite) and `poison` maps to `.poison` (the type creature poison uses). `PlayerDamageTypeTests` (22 tests) covers the mapping over `allCases`, every damage call site except falling ice driven through `advance` (falling ice is tested through `damagePlayer` and the sink), immunities, lethal clamp, replay, save/restore and the digest. `docs/interfaces/cave-world-and-cave-run.md` documents the table and how the type carries across levels and the sanctuary.

Review: approved by an opus reviewer, first on the old base (minor findings fixed), then again after the rebase onto main (four wording findings fixed). Tester PASS on the rebased branch: `PlayerDamageTypeTests` 22 passed, `checks.sh --quick` xctest 3842 passed (47 skipped) and swift-testing 65 passed, warning-gate PASS, empty diff in `Persistence`, `ScenarioFingerprints` and `WarningBaseline.txt`.

QA skipped: areas are sim-rules, the diff touches no AppleHost/, Noirpx.xcodeproj/, Sources/GamePresentation/ or .metal file, and reviewer APPROVE plus tester PASS give command evidence for every criterion. Showcase scenario: none, an internal read-only mapping with no visible effect (fingerprints did not move). Visual check not required.

Unverified: `--full` runs only at delivery; no app launch; falling ice is tested through the damage sink, not through `advance`; the architect spec was not re-reviewed after its first revision; player statuses exist on main but are applied by contact in `advance`, not driven by this type. `lastDamageType` is the latest hit only (blocked hits never reach it; a non-lethal acid tick ends on `.poison` because the same tick's poison loss follows the acid hit) and carries across levels through `lastDamageCause`. A follow-up that drives statuses from the type should read the hit's type at the damage sink rather than `lastDamageType`.
