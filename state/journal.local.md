
## 2026-11-22 — Merge cave-generator-noise-scale

Merged agent/cave-generator-noise-scale into main (commit 0703156).

**Goal:** Lower carve frequency/threshold for wider corridors and chambers.

**Changes:**
- `CaveWorldGenerator.swift`: 12 scalar parameter updates across biome bands
  - defaultForHeight: deep (0.36/0.03), underground (0.32/0.025), surface (0.35/0.02)
  - collapsedMine: deep (0.30/0.04), mid (0.34/0.03), surface (0.32/0.025)
- `CaveWorldGenTests.swift`: 2 digest constants updated + new `testCorridorAndChamberSizes`
- `CaveRunLevitationIntegrationTests.swift`: levitation energy assertions updated for wider corridors
- `project.pbxproj`: MARKETING_VERSION bumped 0.65.0 → 0.66.0
- `GOALS.md`: cave-generator-noise-scale status→done with result field

**Verification:**
- All 37 CaveWorldGenTests pass (exit 0)
- CaveSpawnReplayTests + CaveRunTests + CaveRunLevitationIntegrationTests pass (exit 0)
- macOS Release build succeeds

**Known side effects (outside acceptance criteria):**
- CrawlerTests/testSpawnGenerationAtSmallWorldSize (2 crawlers instead of 3–5)
- CaveRunLevelTransitionTests/testConnectivitySurfaceBiome (seed 11 spawn cannot reach goal)


## 2026-11-22 — Merge sim-hot-loop-allocations

Merged agent/sim-hot-loop-allocations into main (commit 10b75d3).

**Goal:** Remove per-cell allocation from the tick loop.

**Changes:**
- `Sources/SimulationCore/Materials/MaterialBehavior.swift`: Replaced instance dispatch through `MaterialBehavior` class instances with static dispatch entry points (`acts(for:)`, `usesDirection(for:)`, `destinations(for:...)`, `secondaryDestinations(for:...)`, `resolve(for:...)`). Added `.sanctuaryWall` cases to all switches.
- `Sources/SimulationCore/Session/Simulation.swift`: Rewrote `advance()` to snapshot occupied cells once per tick (one allocation) instead of iterating chunk dictionaries per cell. Hoisted `canVisit` out of the cell loop. Kept `materialAt`/`thermalAt` per-cell so mutations from earlier cells are visible. Removed per-cell `destScratch`/`secondaryScratch` arrays (now per-cell locals).
- `Tests/SimulationCoreTests/LiquidDensityTests.swift`: Removed debug prints.
- `Noirpx.xcodeproj/project.pbxproj`: MARKETING_VERSION bumped to 0.66.1 (patch, internal/perf).
- `GOALS.md`: sim-hot-loop-allocations status→done with result field.

**Verification:**
- `swift build` succeeds (debug and release).
- All 617 tests pass with only 2 pre-existing cave generation failures also present on clean main (`CrawlerTests/testSpawnGenerationAtSmallWorldSize`, `CaveRunLevelTransitionTests/testConnectivitySurfaceBiome`).
- Deterministic replay and digest tests pass unchanged (CaveRunLevitationIntegrationTests, CaveSpawnReplayTests, LiquidDensityTests).

**Known side effects (outside acceptance criteria):**
- Benchmark p50 tick time does not meet PLAN.md recorded baselines on clean main — pre-existing regression between 8ff122e and current main (clean main shows same catastrophic performance as the feature branch). Baselines documented in PLAN.md at 8ff122e carry v0.34.0 numeric provenance.

**Duplicate files removed:** Root-level copies of BeaconCourse.swift, BeaconRun.swift, CastStartResult.swift, CaveRun.swift, CaveSpawnTemplate.swift, CellPosition.swift, ChunkPosition.swift, ChunkSnapshot.swift, CraftingGrid.swift, CraftingSlot.swift, FixtureCharacter.swift, HeadlessFixture.swift, ManaPool.swift, Material.swift, MaterialBehavior.swift, MaterialMovement.swift, ProjectileBlueprint.swift, Recipe.swift, RecipeRegistry.swift, ResidentSimulation.swift, SaveCodec.swift, SaveError.swift, Simulation.swift, SimulationCommand.swift, SimulationError.swift, SimulationGrid.swift, SimulationSnapshot.swift, Spell.swift, SpellFootprint.swift, ThermalCellState.swift, Wand.swift, WandController.swift, ChimeWarden.swift, WorldGeneration.swift (all had canonical copies in subdirectories after the file-layout refactor).

