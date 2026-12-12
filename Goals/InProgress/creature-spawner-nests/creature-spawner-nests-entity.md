---
id: creature-spawner-nests-entity
title: SpawnerNest entity type
status: inprogress
priority: 43
complexity: 3
track: noita
depends: []
blocked-by: []
areas: [entities]
group: creature-spawner-nests
---

## Why
Define the `SpawnerNest` entity as a first-class simulation entity alongside `Creature`. It must carry all state needed for runtime spawning (timer, alive count, roster, cap) and be damageable. This is the foundation for all nest behavior.

## Scope
- New file: `Sources/SimulationCore/Session/SpawnerNest.swift`
- `SpawnerNest` struct (value type, `Sendable`, `Equatable`):
  - `id: UInt64` — unique per nest
  - `position: CellPosition` — top-left cell of nest structure
  - `size: CellPosition` — width/height in cells (typically 3×3 or 5×5)
  - `nestKind: NestKind` — enum for visual/behavioral variants (e.g., `.organic`, `.crystal`, `.mechanical`)
  - `roster: [CreatureRosterEntry]` — creatures this nest can spawn (subset of biome roster)
  - `spawnIntervalTicks: Int` — deterministic interval between spawn attempts
  - `maxAliveCreatures: Int` — per-nest population cap
  - `spawnTimer: Int` — counts down to next spawn attempt
  - `aliveCreatureIds: Set<UInt64>` — tracks creatures spawned by this nest that are still alive
  - `health: Int` — current health; 0 = destroyed
  - `maxHealth: Int` — initial health (nestKind-dependent)
  - `destroyed: Bool` — true when health ≤ 0
  - `rngState: UInt64` — per-nest SplitMix64 state for deterministic spawn timing/kind selection
- `NestKind` enum with at least 3 variants, each with distinct `maxHealth`, `size`, and visual identity
- Damage application method: `mutating func applyDamage(_ amount: Int, source: DamageSource) -> Bool` returns true if destroyed this hit
- `CreatureRosterEntry` reference: reuse existing type from `CreatureRosterEntry.swift` (kind, countBudget, depthScaling, spawnRules)
- No rendering, no HUD, no world-gen placement — those are separate sub-goals

## Acceptance
- [ ] `SpawnerNest.swift` compiles and passes `swift build --target SimulationCore`
- [ ] `SpawnerNest` is `Sendable`, `Equatable`, and has no reference cycles
- [ ] `applyDamage` reduces health, sets `destroyed = true` at ≤ 0, returns true only on the killing hit
- [ ] Unit test: `SpawnerNestTests.testDamageAndDestruction` — create nest, apply sub-lethal damage (health reduced, not destroyed), apply lethal damage (destroyed=true, returns true)
- [ ] Unit test: `SpawnerNestTests.testRngStateIsolated` — two nests with same initial rngState produce different spawn sequences after independent advances
- [ ] `simcore-layout.sh` passes (one type per file)

## Result
Added `SpawnerNest` entity type with `NestKind` enum (organic, crystal, mechanical) in `Sources/SimulationCore/Entities/SpawnerNest.swift`. All acceptance criteria met: compiles, `Sendable`/`Equatable`, `applyDamage` with per-kind resistance, 7 unit tests pass (damage/destruction, RNG isolation, timer contract, reset, clamping, Sendable/Equatable). `simcore-layout.sh` and `checks.sh --quick` pass.

Unverified dimensions (explicit non-goals): no visual/HUD/rendering; no snapshot/save integration; no world-gen placement; no spawn execution logic.