---
id: projectile-material-interaction
title: Projectiles dig, ignite, transform, and react with materials on impact
status: planning
priority: 22
track: noita
depends: [projectile-entities, projectile-physics, material-reaction-engine, material-property-catalog]
areas: [sim-rules, spells, sim-engine]
---

## Why

PLAN.md pillar 2 (Spellcraft) lists "terrain-shaping spells" as missing. `digging-spells` (p32, done) added dig ray-casts, but physical projectiles (`projectile-entities` p18, done) pass through materials without interaction. Noita's iconic mechanics — black hole digging, chainsaw cutting, nuke cratering, fire bolt igniting, acid dissolving — require projectiles to modify materials on impact and along trajectory.

## Scope

- **Impact interaction** (in `ProjectileEntity.advance` on collision):
  - Read `MaterialPropertyCatalog` for `digPower`, `igniteChance`, `transformTo`, `explosionRadius`
  - **Dig**: remove material in `digRadius` (circle), spawn `DebrisParticle` for visual feedback
  - **Ignite**: if `igniteChance > 0` and RNG succeeds → set cell to `.fire`, trigger `material-reaction-engine`
  - **Transform**: if `transformTo != nil` → set cell to that material (e.g., transmutation bolt)
  - **Explode**: if `explosionRadius > 0` → enqueue `ExplosionQueue` entry
  - **Trail**: for piercing projectiles, apply dig/ignite/transform along path (every N cells)
- **Projectile blueprint fields** (extend `ProjectileBlueprint`):
  - `digPower: Int` (0 = none, higher = larger radius)
  - `digRadius: Int` (cells)
  - `igniteChance: Float` (0.0–1.0)
  - `transformTo: Material?`
  - `explosionRadius: Int` (0 = none)
  - `trailEffect: TrailEffect?` (none / dig / ignite / transform / acid)
- **Spell recipes** (extend `SpellRecipes`):
  - Black Hole: high `digPower`, large `digRadius`, pulls debris
  - Chainsaw: `digPower` + `trailEffect: .dig` (continuous cut)
  - Fire Bolt: `igniteChance: 0.8`, `explosionRadius: 2`
  - Acid Spit: `trailEffect: .acid` (transforms to `.acid`), `digPower: 1`
  - Nuke: `explosionRadius: 16`, `digPower: 10`
- **Integration**:
  - `material-reaction-engine` handles post-impact reactions (fire spread, acid corrosion)
  - `explosion-propagation` handles explosive projectiles
  - `audio-material-contact` plays impact sounds per material
  - `GPUParticleSystem` for dig/impact particles

## Acceptance

- Black Hole spell → 8-cell radius hole in rock, debris pulled inward
- Chainsaw spell → cuts 20-cell tunnel horizontally through rock
- Fire Bolt → ignites oil pool, starts spreading fire
- Acid Spit → corridor transforms to acid, corrodes rock over time
- Nuke → 16-cell crater, shockwave, debris, screen shake
- All interactions deterministic on replay (same seed, same cast → identical world state)
- Sandbox scenario `ProjectileMaterialInteraction` demonstrates all 5 spell types in 2000 ticks