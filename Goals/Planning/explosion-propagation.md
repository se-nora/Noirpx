---
id: explosion-propagation
title: Explosion shockwave propagation, debris, and material transformation
status: planning
priority: 18
track: noita
depends: [projectile-entities, material-reaction-engine, sim-explosion-queue-ring]
areas: [sim-engine, sim-rules, entities, rendering]
---

## Why

PLAN.md pillar 1 lists "explosions" as missing. `explosions` (p15, done) added basic projectile impact explosions, but the full Noita-style system — spherical shockwave propagation through materials, pressure-based material transformation (rock→sand→empty), flying debris entities with physics, crater formation, and screen shake — is absent. Explosions are the primary world-shaping tool and creature threat.

## Scope

- **Explosion queue** (extends `sim-explosion-queue-ring`): Ring buffer of pending explosions per tick, each with origin, radius, pressure, damage, debris count, and material transformation rules
- **Shockwave propagation** (BFS from origin, per-tick budget):
  - Pressure falls off as `1 / (dist^2)`; stops at `pressure < 0.1`
  - Each cell: apply pressure → if > material.breakPressure → transform (rock→sand, sand→empty, liquids vaporize)
  - Heat pulse: add thermal energy in radius (triggers `material-reaction-engine`)
  - Stops at sanctuary wall, unbreakable borders
- **Debris entities** (extends `ProjectileEntity` / `DebrisParticle`):
  - Spawn `debrisCount` particles with random velocity in hemisphere
  - Materials: rock chunks, gold nuggets, potion flasks (from transformed cells)
  - Physics: gravity, bounce, collision with world/creatures, lifetime 60–120 ticks
  - Rendered via `GPUParticleSystem` (p12, done)
- **Camera shake**: `ExplosionEvent` → `GameModel` → `MetalRenderer` viewport jitter (magnitude ∝ pressure at camera)
- **Audio**: `AudioEvent.explosion(pressure, position, materials)` → spatial playback
- **Integration**:
  - `ProjectileEntity` on impact (explosive flag) → enqueues explosion
  - `ExplosionDamageEvent` → `health-damage-system` for creatures/player
  - `world-dynamic-events-scheduler` for environmental explosions (gas pockets, unstable crystals)

## Acceptance

- Explosive projectile impact → 16-cell radius crater in rock, debris flies outward, camera shakes
- Creature in radius takes damage, knocked back, may catch fire
- Gold nuggets spawn from transformed gold veins, collectible
- Chain reaction: explosion ignites oil → fire spreads → secondary explosions
- Deterministic: same seed, same projectile → identical crater, debris positions, damage
- `SimBenchmark` explosion scene: p95 tick ≤ 8 ms with 3 simultaneous explosions
- Sandbox scenario `ExplosionPropagation` shows crater, debris, chain reaction in 1200 ticks