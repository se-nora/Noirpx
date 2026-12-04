---
id: creature-spell-casters
title: Hostile creatures cast spells via wand pipeline
status: planning
priority: 33
track: noita
depends: [creature-pathfinding-unblock, projectile-creature-interaction, health-damage-system]
blocked-by: []
areas: [entities, spells, sim-rules]
---

## Why

Pillar 2+3 synergy — hostile creatures casting the same physical projectiles the player casts is the defining Noita "everything is simulated" moment; only the player casts today.

## Scope

In SimulationCore, let Creature species carry a small Wand + mana pool and cast via the existing recipe/projectile pipeline (tick-indexed, seeded); new species archetype "caster" that keeps distance and fires; damage routed through the same ExplosionDamageEvent/projectile-hit path as player spells. Out of scope: player-like crafting UI for enemies, boss-specific spellbooks.

## Acceptance

- A caster creature in a deterministic fixture casts a projectile at the player within N ticks of line-of-sight, replay-identical across two runs of the same seed.
- Player can be damaged by an enemy projectile (test asserts health/damage event), and the enemy projectile interacts with materials (uses projectile-material-interaction path).
- Caster mana/cooldown obeys the same Wand rules (no free infinite casts) — test asserts cast count ≤ capacity for a fixed tick budget.

## Evidence Required

Swift test output for new CasterTests (replay digest equality), plus grep showing no new wall-clock/RNG reads in the cast path.