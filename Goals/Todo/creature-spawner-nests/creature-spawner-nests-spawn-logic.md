---
id: creature-spawner-nests-spawn-logic
title: Runtime nest spawn logic
status: todo
priority: 43
complexity: 5
epic: creatures
depends: [creature-spawner-nests-entity, creature-spawner-nests-placement]
blocked-by: []
areas: [entities, sim-rules]
runner: claude
group: creature-spawner-nests
---

## Why
Nests must spawn creatures at deterministic intervals during gameplay, respecting a per-nest population cap (`maxAliveCreatures`) and the run's creature cap (`CaveRun.maxAliveCreatures`, 20 scaled by level). Spawn timing and kind selection must be deterministic from the nest's RNG state.

## Scope
- Extend `SpawnerNest` with spawn logic (in same file or `NestSpawnLogic.swift`):
  - `mutating func trySpawnCreature(materialAt: (CellPosition) -> Material, globalAliveCount: Int, globalCap: Int, nextCreatureId: inout UInt64) -> Creature?`
  - Decrements `spawnTimer` each tick; when ≤ 0, attempts spawn
  - Spawn conditions (all must pass):
    - `!destroyed`
    - `aliveCreatureIds.count < maxAliveCreatures`
    - `globalAliveCount < globalCap` (the caller passes `CaveRun.maxAliveCreatures`)
    - Valid spawn position adjacent to nest (8-connected, empty, solid floor)
  - On successful spawn:
    - Select creature kind from `roster` using nest's `rngState` (weighted by `countBudget × depthScaling`)
    - Create `Creature` at valid adjacent position
    - Add creature ID to `aliveCreatureIds`
    - Reset `spawnTimer = spawnIntervalTicks`
    - Advance `rngState` (consume RNG for kind selection + position)
    - Return the new `Creature`
  - On failed spawn (no valid position or caps reached):
    - Advance `rngState` (consume RNG for kind selection to maintain determinism)
    - Reset `spawnTimer = spawnIntervalTicks` (don't get stuck)
    - Return `nil`
- Valid spawn position search: check 8 neighbors of nest footprint center, then expanding rings up to distance 5
- Per-nest RNG: `SplitMix64` seeded at placement; `rngState` is the current state (64-bit), not the full struct
- Global cap interaction: nest spawns count toward the existing `CaveRun.maxAliveCreatures`
- No creature roster changes — reuses existing `CreatureRosterEntry` and `CreatureSpecies` catalog

## Acceptance
- [ ] Unit test: `NestSpawnLogicTests.testSpawnTimerAndInterval` — nest spawns at exact intervals when conditions allow
- [ ] Unit test: `NestSpawnLogicTests.testPerNestCap` — nest stops spawning when `aliveCreatureIds.count == maxAliveCreatures`; resumes when creatures die
- [ ] Unit test: `NestSpawnLogicTests.testGlobalCap` — nest refuses spawn when the global alive count has reached the cap
- [ ] Unit test: `NestSpawnLogicTests.testDeterministicKindSelection` — same rngState → same sequence of kinds across multiple spawns
- [ ] Unit test: `NestSpawnLogicTests.testDestroyedNestNoSpawn` — destroyed nest never spawns
- [ ] Unit test: `NestSpawnLogicTests.testValidPositionSearch` — spawns adjacent to nest, not inside walls/other creatures
- [ ] Unit test: `NestSpawnLogicTests.testRngAdvancesOnFailedSpawn` — RNG advances even when spawn fails (determinism preserved)
- [ ] `simcore-layout.sh` passes