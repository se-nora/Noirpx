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