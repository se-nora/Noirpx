---
id: creature-spawner-nests-integration
title: CaveRun integration, snapshots, digest, and test coverage
status: todo
priority: 43
complexity: 7
track: noita
depends: [creature-spawner-nests-entity, creature-spawner-nests-placement, creature-spawner-nests-spawn-logic, creature-spawner-nests-destruction]
blocked-by: []
areas: [entities, sim-rules, persistence]
runner: claude
group: creature-spawner-nests
---

## Why
Wire nests into `CaveRun` lifecycle: placement at init, ticking each frame, snapshot inclusion, digest folding, save/load, and comprehensive tests. This is the integration glue that makes nests a first-class gameplay system.

## Scope
- `CaveRun` changes:
  - `nests: [SpawnerNest] = []` — array of active nests
  - `nextNestId: UInt64 = 1` — ID allocator
  - In `init`: call `generateNestSpawns` after `spawnCreatures`; construct `SpawnerNest` for each `NestSpawn`, assign IDs, add to `nests`
  - `mutating func advanceNests()` — called in `advance` after `advanceCreatures`:
    - For each alive nest: decrement `spawnTimer`; call `trySpawnCreature`; if creature returned, append to `creatures`
    - Apply damage (projectile, explosion, material) per `creature-spawner-nests-destruction`
    - Filter out destroyed nests (or mark and skip)
  - `advance` calls `advanceNests()` in the tick pipeline
- Snapshot & digest:
  - `SimulationSnapshot` includes `nests: [SpawnerNest]` (value types, `Sendable`)
  - `digest` folds nest state: count, then per nest (id, position, kind, health, spawnTimer, aliveCreatureIds count, rngState)
  - `SaveCodec` encodes/decodes nests (version bump if needed)
- Tests:
  - `CaveRunTests.testNestLifecycle` — nest placed, spawns creatures, takes damage, destroyed, spawns stop
  - `CaveRunTests.testNestDeterministicReplay` — same seed → identical nest positions, spawn sequences, destruction timing
  - `CaveRunTests.testNestSnapshotDigest` — digest matches across two runs with same seed
  - `CaveRunTests.testNestSaveLoad` — save mid-run with nests, load, state identical
  - `CreatureSpawnTests` extended: verify nests don't interfere with creature spawn budgets
- No HUD/rendering changes — separate presentation goal if needed

## Acceptance
- [ ] `swift test --parallel -c release` passes (all existing + new tests)
- [ ] Deterministic replay: 10 seeds × 3 levels × 2 runs each → identical nest state at every tick
- [ ] Digest invariance: `testFixtureReplayAndGoldenDigest` passes (or golden digest updated with documented change)
- [ ] Save/load: mid-run save with active nests loads correctly
- [ ] Global creature cap (20) respected with nests + initial spawns combined
- [ ] No regression in `CreatureSpawnTests`, `CaveRunTests`, `CreatureTests`
- [ ] `simcore-layout.sh` passes
- [ ] `scripts/checks.sh --quick` passes