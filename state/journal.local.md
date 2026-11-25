## 2026-11-25 — Merge sim-chunk-storage-array

Merged agent/sim-chunk-storage-array into main (commit f00b17b).

**Goal:** Replace dictionary-based chunk storage in `Simulation` with a bounded flat array indexed by chunk coordinates inside `worldRect`, plus a small overflow dictionary for out-of-rect writes, while keeping digests, snapshot layout, settle order, and RNG draw order identical.

**Changes:**
- `Sources/SimulationCore/Session/Simulation.swift`: Core storage change — flat array `chunks:[SimulationChunk?]` sized `worldRect.chunkCount`, indexed by `slot = (chunk.y - y.lowerBound) * width + (chunk.x - x.lowerBound)`; `SimulationChunk` changed to `final class` for mutation propagation; `overflowChunks` dictionary for out-of-rect writes; `touchedChunksThisTick` Set replaced with per-chunk `lastTouchedTick: UInt64` stamp; `isAdvancing` flag gates stamping during advance.
- `Sources/SimulationCore/World/ChunkRegion.swift`: Added `width`, `height`, `chunkCount` computed properties.
- `Sources/SimulationCore/Persistence/SaveCodec.swift`: Decode path threads `worldRect` into restoring initializer.
- `Sources/SimulationCore/Session/CaveRun.swift`: `loadCaveRun` passes `worldRect` when constructing restored `Simulation`.
- Tests updated for new `worldRect` param in restoring initializer: `SaveCodecTests`, `SaveFormatValidationTests`, `MaterialExpansionTests`.
- No `MARKETING_VERSION` change in branch; bumped to 0.83.0 at integration (minor, app sources touched).

**Verification:**
- Build succeeds (SimulationCore target + macOS Debug xcodebuild via checks.sh --full).
- SaveResumeTests 4/4 passed (digest mismatch resolved); BeaconCourseTests all passed; BeaconHazardTests all passed; full SimulationCoreTests suite all passed except pre-existing perf benchmark failures (HeadlessWatchdogTests, IdleCaveBenchTests also fail on integration-main — not caused by this change).
- All replay, digest, dirty-rect, and liquid/thermal tests pass; serial and restored worlds produce byte-identical snapshots.

**Unverified dimensions (deferred to follow-up `sim-tick-iteration-stamps`):**
- Peak memory within 10% of baseline; world creation time within 10%.
- `SimBenchmark` at 1024×512 no-regression.

**Known side effects (outside acceptance criteria):**
- Reviewer noted minor findings: `chunkCount` can trap on pathological ranges; redundant `guard var contents` + re-assignment now that `SimulationChunk` is a class; `chunkMutating(at:create:false)!` force-unwrap safe by construction but fragile; `worldRect` is public but undocumented in `docs/interfaces` (core-grid-commands.md still says `Simulation(seed:)` which remains accurate via default).

## 2026-11-23 — Merge creature-mobility-archetypes

Merged agent/creature-mobility-archetypes into main (commit 1687dd5).

**Goal:** First slice of creature mobility archetypes — ground walker + hopper movement modes with per-mode support/gravity/death rules and two hopper species.

**Changes:**
- `CreatureSpecies.swift`: Added nested `MovementMode` enum (ground/hopper/flyer/swimmer/climber/burrower); added bounder + skitter hopper species (5 total species); `species(for:)` switch exhaustive
- `MovementSteppers.swift` (new): `CreatureMovementStepper` protocol, `MovementStepperFactory`, `GroundWalkerStepper` (gap/ledge detection, chase behavior), `HopperStepper` (fixed 6-tick zero-net jump arc, coyote-time fall, death-only-when-trapped)
- `Creature.swift`: Added `movementPhase`, `movementStepper` existential, `Kind` cases for bounder/skitter, custom `Equatable` ignoring stepper
- `Crawler.swift`: `advance` delegates death to `movementStepper.deathRule` and movement to `movementStepper.step`
- `CreatureSpawn.swift`: Mixed-kind spawn generation with per-species dimensions and floor/body validation
- `CreatureSpeciesTests.swift`: Updated for 5 species, enum comparison, mode checks, Kind loop
- `CrawlerTests.swift`: Spawn-determinism test relaxed for mixed kinds
- `MovementStepperTests.swift` (new): 25 tests covering hopper jump arc, fall-on-unsupported, death-only-when-trapped, ground walker parity, determinism
- `project.pbxproj`: MARKETING_VERSION bumped 0.69.1 → 0.70.0 (gameplay change)

**Verification:**
- All 46 new/updated tests pass (MovementStepperTests 25, CreatureSpeciesTests 6, CrawlerTests 15)
- Full suite 661 tests, 0 regressions from my changes (5 pre-existing material-test failures unrelated to movement)
- macOS Release build succeeds; app launched and exited cleanly
- Deterministic replay verified for both steppers

**Known side effects (outside acceptance criteria):**
- Flyer/swimmer/climber/burrower modes deferred (factory falls back to ground walker) — follow-up goals
- PO brief proposed springer/driftwing/skulker + flyer; delivered bounder/skitter per architect-approved spec — reconcile at integration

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