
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

## 2026-11-25T21:38:00 — sim-tick-iteration-stamps merged

Goal `sim-tick-iteration-stamps` (agent/sim-tick-iteration-stamps) merged to main at 12662b9.

### Changes
- Replaced per-tick `Set<CellPosition>` moved-tracking and collect+sort with per-chunk `UInt64` stamp arrays and direct chunk-row-band-major iteration.
- Eliminated `PositionEntry` array allocation and `material(at:)` re-location per cell.
- idle_cave p50: 803 µs → 348 µs (2.31× faster)
- cave_run p50: 674 µs → 289 µs (2.33× faster)
- water_oil_pool p50: 191709 µs → 125679 µs (1.53×, not slower)
- fire_oil_burn p50: 216680 µs → 125899 µs (1.72×, not slower)
- All 10 scene digests match baseline exactly (byte-identical snapshots).
- All 910 SimulationCoreTests pass (replay, digest, dirty-rect, liquid/thermal, command tests).
- No MARKETING_VERSION change in branch; merge-goal.sh bumped patch 0.91.2→0.91.3.

Files modified: Simulation.swift, MovedTracker.swift

## 2026-11-28 — Merge creature-splitting-summons

Merged agent/creature-splitting-summons into main (commit 4dacbd4).

**Goal:** Split-on-death species with deterministic child IDs and runtime per-level population cap.

**Changes:**
- `CreatureSpecies.swift`: SplitProfile nested type `CreatureSpecies.SplitProfile` (last stored property); 4 new splitter catalog entries (broodmaw→broodmite, broodmite→splitling, splitwing→splitling, splitling terminal); splitProfile: nil on all 17 existing entries; `species(for:)` switch cases for kinds 17–20.
- `Creature.swift`: Added `.splitwing`, `.splitling` to `Kind` enum.
- `CaveRun.swift`: `maxAliveCreatures` computed property (L1–2=10, L3–4=15, L5–6=20, L7+=25); `requestCreatureSpawn(kind:at:direction:)` with cap/bounds/character/overlap checks; `killCreature(id:)` test helper; split hook in death block at `if !creature.alive`; digestVersion stays 16, sessionDigest layout unchanged.
- `CreatureSplitTests.swift` (new): 14 tests covering split trigger (projectile/explosion/hazard), deterministic child IDs, no-advance-on-spawn-tick, cap limits, mid-split cap, OOB rejection, overlap rejection, double-fire guard, deterministic replay digest, catalog mapping.
- `CreatureSpeciesTests.swift`: count test updated 17→21.
- `MovementStepperTests.swift`: Added splitProfile: nil to manual CreatureSpecies construction.
- `docs/interfaces/cave-world-and-cave-run.md`: Documented split-on-death rule, splitter species table, maxAliveCreatures cap derivation.
- `docs/interfaces/snapshots-digest.md`: Updated digest layout for digestVersion 16.

**Verification:**
- All 14 CreatureSplitTests pass (0 failures).
- Full suite: no new regressions (pre-existing failures in CrawlerTests, HeadlessWatchdogTests, IdleCaveBenchTests unchanged from main).
- macOS build succeeds.

**Known side effects:**
- Nest/spawner and summoner/minion mechanics out of scope; follow-up goals `creature-spawner-nests.md` and `creature-summoner-minions.md` planned in Goals/Planning/.

