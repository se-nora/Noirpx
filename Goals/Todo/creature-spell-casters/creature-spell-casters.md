---
id: creature-spell-casters
title: Hostile creatures cast spells via wand pipeline
status: todo
priority: 33
complexity: 3
track: noita
depends: [creature-pathfinding-unblock, projectile-creature-interaction, health-damage-system]
blocked-by: []
areas: [entities, spells, sim-rules]
group: creature-spell-casters
---

## Why

Pillar 2+3 synergy — hostile creatures casting the same physical projectiles the player casts is the defining Noita "everything is simulated" moment; only the player casts today.

## Scope

In SimulationCore, let Creature species carry a small Wand + mana pool and cast via the existing recipe/projectile pipeline (tick-indexed, seeded); new species archetype "caster" that keeps distance and fires; damage routed through the same ExplosionDamageEvent/projectile-hit path as player spells. Out of scope: player-like crafting UI for enemies, boss-specific spellbooks.

### Sub-goals (must all merge before this parent dispatches)

- `creature-wand-casting-core` — Wand + ManaPool + WandController on CreatureSpecies/Creature; caster attack mode (keeps distance, triggers tryStartCast() on LOS); wandController.tick() emits PendingCasts as ProjectileSpawn entries in TickResult.
- `creature-wand-casting-integration` — CaveRun processes creature wand casts each tick, spawns projectiles via Simulation.spawnProjectile, routes player damage through the projectile-creature-interaction hit path.

## Acceptance

- A caster creature in a deterministic fixture casts a projectile at the player within 60 ticks of line-of-sight, replay-identical across two runs of the same seed (same digest).
- Player can be damaged by an enemy projectile (test asserts health/damage event), and the enemy projectile interacts with materials (uses projectile-material-interaction path).
- Caster mana/cooldown obeys Wand rules — over a 300-tick budget with a 4-slot firebolt wand (manaMax=100, manaRegen=1, cooldown=30), cast count ≤ 40 (bounded by mana + per-slot cooldown, not infinite).

## Evidence Required

Swift test output for new CasterTests (replay digest equality), plus grep showing no new wall-clock/RNG reads in the cast path beyond WandController's per-wand SplitMix64.
