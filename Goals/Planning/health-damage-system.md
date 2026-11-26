---
id: health-damage-system
title: Health and damage system
status: planning
priority: 48
track: noita
depends: [character-controller]
blocked-by: []
areas: [sim-rules, character]
group: ""
---

## Why

PLAN.md pillar 1 lists "health/damage (partial in CaveRun)" as incomplete. `CaveRun` defines `DamageCause` and tracks health/outcome but lacks a unified damage pipeline: damage numbers, invincibility frames, knockback, resistance/weakness per material, status effects (burning, poisoned, frozen), and healing. Creatures (planned in creature-*) also need to take damage. A single damage system serves both player and creatures.

## Scope

- Damage event struct: amount, cause, source position, damage type (physical, fire, explosive, chemical, magical)
- Health component: current/max health, invincibility timer, damage multiplier per type
- Damage application: clamp, apply multipliers, trigger invincibility, knockback vector, status effect application
- Status effects: burning (fire damage over time), poisoned (acid damage over time), frozen (slowed, brittle), stunned
- Healing: instant heal, regeneration over time, max health increases
- Death handling: character -> CaveRun outcome; creature -> corpse/loot (creature-corpse-loot-carry)
- All deterministic: same damage events = same health trajectory

Out of scope: UI health bar, damage numbers rendering, specific creature resistances (data-driven later).

## Acceptance

- Character takes correct damage from each `DamageCause` with knockback and invincibility frames
- Status effects apply, tick, and expire deterministically
- Healing restores health up to max; max health increases persist
- Creatures (when implemented) use the same damage pipeline
- Deterministic replay: identical damage sequence = identical health timeline