---
id: explosion-mechanics
title: Explosion damage, terrain destruction, and particle emission
status: planning
priority: 19
track: noita
depends: [sim-explosion-queue-ring, particle-debris-system]
blocked-by: []
areas: [sim-engine, sim-rules]
---

## Why

PLAN.md pillar 1 (living material world) lists "explosions (`explosions`)" as missing. The `sim-explosion-queue-ring` goal (p30, ready) provides the explosion event queue infrastructure. This goal implements the actual explosion mechanics: radial damage to creatures/player, terrain destruction (material removal/conversion), shockwave physics, and integration with the particle debris system.

## Scope

**Core (SimulationCore):**
- `Explosion.resolve(at: CellPosition, power: Int, rng: inout SplitMix64) -> ExplosionResult` — pure function
  - Radial damage falloff: `damage = power * (1 - distance / radius)^2`, radius = `power / 4 + 2`
  - Terrain destruction: materials within radius converted to `empty` or `fire`/`steam` based on material flammability/heat
  - Shockwave: applies impulse to creatures/player/rigid bodies within radius (uses `RigidBodyCommand` and `Character` velocity)
  - Emits `ExplosionDamageEvent` for HUD/damage numbers
  - Spawns debris via `spawnDebris` (from `particle-debris-system`)
  - Returns `ExplosionResult` with affected cells, damaged entities, debris spawned

**Integration:**
- `Simulation.applyExplosion()` consumes explosion queue from `sim-explosion-queue-ring`, calls `Explosion.resolve`
- Wand spell `explosion` projectile triggers explosion on impact
- Material reactions (future) can trigger explosions (e.g., gunpowder ignition)
- Creature death explosions (future)

**Tests:**
- Unit tests: damage falloff curve, terrain destruction patterns, impulse vectors, determinism
- Sandbox scenario `ExplosionMechanics` — scripted explosion in varied terrain, verifies crater shape, damage to dummy creature, debris count

## Acceptance

- Explosion at power 20 creates ~10-cell radius crater, destroys powders/liquids, converts flammables to fire, leaves rock partially damaged
- Damage to creature at distance 3 cells ≈ 75% of max; at radius edge ≈ 0
- Impulse throws character/creatures radially outward; magnitude matches `RigidBody` impulse formula
- Debris particles spawned (requires `particle-debris-system`); count scales with power
- Deterministic: same seed + position + power → identical crater, damage, debris
- Sandbox scenario renders to MP4; `swift test --parallel -c release` passes

## Result

Written at delivery.