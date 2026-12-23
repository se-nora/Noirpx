---
id: creature-spawner-nests-placement
title: Nest placement during world generation
status: inprogress
priority: 43
complexity: 6
track: noita
depends: [creature-spawner-nests-entity]
blocked-by: []
areas: [entities, world-gen]
runner: claude
group: creature-spawner-nests
---

## Why
Nests must be placed in the world during generation at valid positions: on solid floors, away from spawn pad, sanctuary, descent corridor, and other nests/creatures. Placement must be deterministic from the world seed.

## Scope
- New file: `Sources/SimulationCore/Session/NestPlacement.swift`
- `generateNestSpawns(...)` function mirroring `generateCreatureSpawns` signature:
  - Inputs: seed, width, height, layout, termination, materialAt, biomeRoster, biomeBands, level, biomeName
  - Returns: `[NestSpawn]` where `NestSpawn` = `{ position: CellPosition, nestKind: NestKind, rosterIndices: [Int] }`
- Placement rules (validated against **final stamped world**):
  - Solid floor under entire nest footprint
  - Body cells (nest footprint) all empty
  - Chebyshev distance ≥ 15 from spawn pad center
  - Outside descent corridor (dilated by nest width + 2)
  - Not overlapping sanctuaryWall material
  - Not overlapping any `CreatureSpawn` position (creature body rects)
  - Not overlapping other nests (Chebyshev ≥ 12 between nest centers)
  - Within world bounds (1..width-1, 1..height-1 with margin for size)
  - Fall limit: nest bottom > fallLimit + 2
- Per-biome nest configuration: each biome defines 1–3 nest kinds with weights, roster subsets, and spawnInterval/maxAlive ranges
- Deterministic RNG: seeded from world seed + level + biome + "nest" domain separator (FNV-1a hash of "nest")
- Maximum nests per level: 5 (configurable constant)
- Integration point: called from `CaveRun.init` after `spawnCreatures`, before `spawnBiomeHazards`

## Acceptance
- [ ] `generateNestSpawns` returns valid positions for all 8 biomes across 10 seeds each
- [ ] Unit test: `NestPlacementTests.testPlacementValidity` — every returned nest satisfies all placement rules
- [ ] Unit test: `NestPlacementTests.testDeterminism` — same seed → identical nest positions/kinds/rosters
- [ ] Unit test: `NestPlacementTests.testExclusionZones` — no nests in spawn pad, corridor, sanctuary, or overlapping creatures
- [ ] Unit test: `NestPlacementTests.testMaxNestsPerLevel` — never more than 5 nests per level
- [ ] Unit test: `NestPlacementTests.testBiomeVariation` — different biomes produce different nest kind distributions
- [ ] `simcore-layout.sh` passes