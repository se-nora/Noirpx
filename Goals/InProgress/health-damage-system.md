---
id: health-damage-system
title: Health and damage system
status: inprogress
priority: 48
complexity: 3
track: noita
depends: [player-typed-damage, player-status-effect-slots, player-status-hazard-mapping]
blocked-by: []
areas: [sim-rules]
runner: claude
group: health-damage-system
---

## Why

PLAN.md pillar 1 lists "health/damage (partial in CaveRun)" as incomplete. `CaveRun` defines `DamageCause` and tracks health/outcome but lacks a unified damage pipeline: damage numbers, knockback, status effects (burning, poisoned, frozen), and healing. There are no invincibility frames, by design: every damage source applies on each tick it is present. Creatures (already implemented) take damage through a full typed pipeline (`DamageType` → multiplier → armor → health → status side effect). A single damage system serves both player and creatures.

This parent goal tracks the full feature set. Sub-goals deliver the smallest coherent slices for M4 (Noita-like core loop) and beyond.

## Scope

**M4 Minimum (first slice):**
- **player-typed-damage**: Map each `DamageCause` → `DamageType` (fire→`.fire`, acid→`.acid`, explosion→`.explosive`, contact/fall→`.physical`) so status effects can trigger from the correct damage type. Flat HP damage only — no player `ResistanceProfile`, armor, or resistance math (perks provide immunity; full profiles are M5).
- **player-status-effect-slots**: Add `StatusSlots` to the player (`FixtureCharacter`/`CaveRun` state) with per-tick tickdown/expiry and periodic damage application (burning→fire DoT, poisoned→poison DoT) without re-applying status side effects.
- **player-status-hazard-mapping**: Hazard contact applies status effects: fire/lava→burning, acid→poisoned, explosion→stunned. Uses the refresh rule (`max` duration).

**Post-M4 (future sub-goals):**
- **player-knockback**: Knockback impulse from explosions and creature contact (depends on `character-kick`).
- **player-healing**: Instant heal, regeneration, max health increases beyond perk bonus (sanctuary already heals fully).

Out of scope: UI health bar, damage numbers rendering, specific creature resistances (data-driven later), frozen/wet player statuses (deferred), levitation status effects (separate `levitation` goal).

## Acceptance

- Character takes typed damage from each `DamageCause` with correct `DamageType` mapping
- Status effects apply, tick, and expire deterministically on the player (burning, poisoned, stunned)
- Healing restores health up to max (sanctuary full heal persists); max health increases via perks
- Creatures (already implemented) use the same damage pipeline types/structs (`DamageType`, `CreatureStatus`, `StatusEffect`)
- Deterministic replay: identical damage sequence = identical health timeline

## Result

Verification-only pass; no source changes. All M4 minimum acceptance criteria were already satisfied on main at `dd47e9129` by the three merged sub-goals: `player-typed-damage` (0.392.0: `DamageCause` → `DamageType` exhaustive mapping at `PlayerVitals.swift:43-51`), `player-status-effect-slots` (0.290.0: `StatusSlots` tickdown/expiry + periodic damage), `player-status-hazard-mapping` (0.291.0: hazard contact → burning/poisoned/stunned with max-duration refresh). Healing pre-exists on main: sanctuary full heal to `effectiveMaxHealth` (`CaveRun.swift:1055`), `selectPerk(.maxHealth)` +30 HP heal capped at `effectiveMaxHealth` (`CaveRun.swift:1210-1211`, `maxHealthPerkBonus = 30` at `:25`), `effectiveMaxHealth` at `:277`. The healing criterion's test evidence is the `--quick` unit-tests step (full non-slow suite, including `PerkExpansionTests`), not a targeted filter.

Tester evidence (on main, no code changed): `swift test --filter PlayerDamageTypeTests -c release` 22 passed, 0 failures; `swift test --filter "PlayerStatus|PlayerHazardStatus" -c release` all pass (PlayerHazardStatusTests 30, PlayerStatus family 68 across seven classes), 0 failures; `NOIRPX_WARNING_GATE=1 scripts/checks.sh --quick` EXIT_CODE=0 (629s, all gates PASS). QA verdict ACCEPT (all five criteria mapped to passing suites and source anchors). PO acceptance ACCEPT.

Unverified (outside the five criteria): `--full` gate (hosted `AppleHostTests`, TSan phased replay, headless smoke) runs only at delivery; the showcase MP4 was not visually reviewed; physical iPhone and sustained performance not measured; QA verified evidence by inspection without independently re-running commands. PO brief cited a stale "PlayerStatus 29" count (main has 23; 29 was from 0.290.0); no coverage loss.

Remaining work is out of scope for this parent goal and is post-M4, filed as Planning goals `player-knockback`, `player-healing-sources` and `player-resistance-profile`; UI health bar / damage numbers and wet/levitation statuses stay unfiled. Note: the player can already be frozen (ice, `CaveRun.swift:944`), so the "frozen player statuses deferred" scope line above is stale.