---
id: creature-spawner-nests-destruction
title: Nest destruction and damage handling
status: todo
priority: 43
complexity: 5
epic: creatures
depends: [creature-spawner-nests-entity]
blocked-by: []
areas: [entities, sim-rules]
runner: claude
group: creature-spawner-nests
---

## Why
Nests must be destructible by player actions (spells, explosions, wands) and environmental hazards (fire, acid, lava). When destroyed, they cease spawning permanently. This creates the "escalation zone" gameplay where players prioritize destroying nests.

## Scope
- Damage sources that affect nests:
  - Projectile hits (via `Simulation.lastProjectilePaths` — same as creatures)
  - Explosion damage (via `Simulation.lastExplosionDamage` — same as creatures)
  - Material contact damage (nest footprint overlaps fire/lava/acid each tick)
  - Charge dash / melee contact (if nest occupies same cells as damaging entity)
- Damage application in `CaveRun.advanceNests()` (new function, called after `advanceCreatures`):
  - Iterate all nests; for each alive nest:
    - Check projectile hits: nest footprint intersects projectile path
    - Check explosion: nest center within explosion radius
    - Check material damage: any nest footprint cell has fire/lava/acid
    - Apply damage via `nest.applyDamage(amount, source: .projectile/.explosion/.material)`
    - If destroyed this tick: mark for cleanup, stop future spawns
- Nest footprint for collision: all cells in `position.x..<position.x+size.x`, `position.y..<position.y+size.y`
- No new damage types — reuse `DamageType` and `DamageSource` enums
- Nest resistance profile: define per `NestKind` (e.g., organic weak to fire, crystal resistant to physical)
- Death effects: a destroyed nest leaves real material cells or debris (reuse `CreatureRemains` or `ExplosionSpawn`) and publishes a `NestDestructionEvent` for audio; no draw-only particles
- Cleanup: destroyed nests removed from `CaveRun.nests` array (or marked `destroyed=true` and filtered)

## Acceptance
- [ ] Unit test: `NestDestructionTests.testProjectileDamage` — projectile hitting nest footprint damages nest
- [ ] Unit test: `NestDestructionTests.testExplosionDamage` — explosion within radius damages nest
- [ ] Unit test: `NestDestructionTests.testMaterialDamage` — nest on fire/lava/acid takes damage each tick
- [ ] Unit test: `NestDestructionTests.testDestructionStopsSpawns` — destroyed nest returns nil from `trySpawnCreature`
- [ ] Unit test: `NestDestructionTests.testResistanceProfile` — different NestKinds take different damage from same source
- [ ] Unit test: `NestDestructionTests.testCleanup` — destroyed nests removed from array or filtered
- [ ] Integration test: `CaveRunTests.testNestDestructionInGameplay` — player can destroy nest with firebolt, spawns stop
- [ ] `simcore-layout.sh` passes