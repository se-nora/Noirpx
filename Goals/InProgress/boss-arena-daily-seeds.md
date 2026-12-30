---
id: boss-arena-daily-seeds
title: Check generated worlds on five daily seeds instead of large sweeps
status: inprogress
priority: 1
epic: testing
depends: []
blocked-by: []
areas: [worldgen]
runner: claude
complexity: 4
---

## Why

The project owner finds merges too slow and asked that `BossArenaGenerationTests` run only five seeds. The seeds are
to be random but replayable: drawn from a starting seed that comes from the current day, and that starting seed is
logged when a test fails. Other tests that generate too many worlds get the same change. The owner wants this
shipped ahead of other work, because it shortens every later merge check.

`test-suite-profile-and-prune` measured `BossArenaGenerationTests` at 1602 s, of which one 300-world test took 1045 s,
and the 80-world nest sweep at 570 s.

## Scope

- One shared source of the day's seeds for the tests (`DailyWorld`), with an environment variable that replays a
  starting seed.
- Every test that generates a world starts from that seed. A test with one world uses it; a test with more worlds uses
  the five seeds derived from it.
- A failure on a daily seed shows a bug, in the game or in what the test assumes. It is fixed, not avoided by going
  back to a fixed seed.
- Exempt: the comparison videos, and tests that compare with stored output (digests, fingerprints, save bytes, replay
  tables), which need the seed the output was recorded with.

## Acceptance

- `BossArenaGenerationTests` generates its level-8 fixture for five seeds only, and no committed world test covers more
  than five seeds.
- The same day, or the same starting seed, gives the same five seeds.
- A failing test that uses the daily seeds names its starting seed, and the log names it even after a crash.
- Each failure the daily seeds show while this goal is open is fixed. A failure on a later day is a new goal.
- App source changes only where a daily seed revealed a bug in the game.


## Result

Every test that generates a world starts from the seed of the current UTC day (`DailyWorld.seed`). A test with more
than one world uses five seeds, that one and four drawn from it (`DailyWorld.seeds`). A failing test and the log name
the starting seed; `NOIRPX_WORLD_SEED=<seed>` replays it.

### Bugs the changing seeds found in the game

- Acid from a distant pool could eat its way into a generated structure. `AcidContainment` turns every body of acid
  that can reach one into rock.
- A biome band got no structure when hazards lay near every place that could hold it. `StructureGenerator` then takes a
  place whose hazards it can turn into rock.
- A boss level could not start in one of the 790 worlds tried: a pool beside the spawn shaft's landing left no way to
  carve to any arena, and the run threw `bossArenaPlacementFailed`. `BossArenaPlacer` now skips places the spawn cannot
  be connected to, and turns the pool that seals the spawn in into rock when no place is left. Levels that already got
  an arena keep their cells.
- A vault could be buried beside the spawn, where the safety margin turned its magic liquid into rock. Vaults kept their
  distance from the cave's natural spawn; they now keep it from the spawn room that replaces it.
- Permafrost beside a lava pool melted in the first ticks. Lava lights flames in the open cells around it, and those
  reach over the rim, two cells from the pool. `containLava` now turns permafrost and gunpowder into rock wherever the
  lava or one of those flames touches them.

These fixes change generated cells for some seeds, so the level 4 pin of `CaveStructureTemplateTests` (seed 42) is
recorded again; the other pins did not move. No version is bumped, as for lava containment: the digest format and the
simulation rules are unchanged. A Cave Run save stores its own cells, and loading checks the generated spawn and
extents, which the fixes do not move. The streamed world's cells and `terrainVersion` are unchanged.

### Tests that assumed one particular world

- Walkers and paint were placed at fixed offsets, in rock or in the air. Placement now asks the species' own movement
  rule for ground, and paint goes to cells that can change.
- The descent and gallery helpers got stuck under overhangs. They slow falls, back off and take a running jump. The
  hosted tests share them through `WorldTestSupport` instead of keeping copies.
- `StreamedWorldContentBudgetTests` underestimated how far lava spreads in bands 1 and 6. Its factors are measured
  again, which covers part of `streamed-lava-budget-coverage`; that goal's wider sampling is still open.
- Tests saved a run in mid-air over a cavern, put a crawler beside loose powder that slid into its body, and expected a
  save header without the pack flag. They now pick a standing spot, a clear ledge and the flag of the world at hand.
- Tests expected an empty command queue, a healmender that lives on, and a paintable cell in the middle row of every
  chunk. Creatures queue commands, a healmender can die, and a sanctuary floor can fill the row; the tests allow for it.
- Test rooms were painted into worlds whose own creatures, loose coal or open caves got in the way: a crawler stood in
  a helper's place, a blast threw coal onto the pad, the player fell out before the floor was painted. The rooms are
  now deeper, higher or entered last.
- A scripted fight waited for a crawler to walk up and bite, but one grain of another creature's remains stopped it. The
  crawler now starts beside the player. Chasers that stall at bumps are the open goal `streamed-creature-pathing`.
- A test painted a room and a shaft of 3,509 and 494 cells in one tick, but a tick applies at most 148 painted cells and
  drops the rest. It now uses brush strokes, which have no such limit.
- Patrol tests picked a creature that lava killed or that walked out of the simulated chunks. They now pick one that
  lives through the whole test when nobody comes near.
- A test looked for lava in five quarter-size worlds; 33 of 100 such worlds have none in the deep band. It now uses a
  game-size world, where 100 of 100 have some.
- `testCavernClearanceMeetsCharacter` checks only the game's world size. In a quarter-size world, which only tests and
  tools use, the walls of the spawn shaft can cut off a large part of the cave (15 of 400 worlds).
- Several expectations were numbers from one world (pack sizes, gold veins, save points). They are derived from the
  generated world.
- `GameModelMusicTests` and `MusicLowHealthTests` expected the surface track of one seed; each seed and level picks one
  of two. They ask `MusicVariant` which one plays.
- `SanctuaryPerkHostTests` put a fixed perk choice beside a shop that already sold one of those perks, which a save
  refuses. It takes them out of the shop, as the generator does.

### Tests that keep a recorded seed

Each compares with stored output or measures a fixed scene, and uses at most five seeds.

- Digests and fingerprints: `BiomeRegistryTests` baseline, `CaveStructureTemplateTests` pins, `SnapshotDigestPinTests`,
  `RestingMaterialDigestPinTests`, `StreamedWorldGeneratorFingerprintTests`, `StreamedSanctuaryGenerationTests` and
  `StreamedWorldBlendTests` fingerprints, `StreamedCreatureSpawnPlanTests` lists, `CreaturePathfindingTests` golden
  path, `TerritoryGenerator` pins, `CreatureRelationsSaveTests` stored hashes,
  `CaveWorldGenTests.testNonFittingRegression`.
- Replay tables: `CaveRunTests` replay and phased tables, `CaveSpawnReplayTests` `testLiveReplayRep_*` and
  `testPhasedReplayRep_*`, `StreamedWorldReplayTests`, `StreamedWorldPriorityReplayTests`, `StreamedRunReplayTests`,
  `HeadlessStateRouteTests` and the cave-run route of `HeadlessHostTests`.
- Save fixtures: `SanctuarySaveFixtureTests`, `StreamedRunMutationSupport`.
- Scenes with recorded values: the lighting cave of `LightingTests` (also used by the Metal, tile-list and wand light
  tests), `CreatureDefensesTests`, the hand-built world of `NestPlacementTests.testDeterminism`, `SanctuaryShop` tests,
  the seed-7 level-6 world of `GeneratedRangedCreatureTests` (a recorded hit at tick 26).
- Benchmarks: `BackgroundPatternBenchmarkTests`, `IdleCaveBenchTests`, `StreamedSaveHeavyDigBenchmark`,
  `StreamingBenchmark`, `SimBenchmark` scenes, `DevicePhasedBenchmarkTests`.

### Tests removed or merged

Each repeated a rule that another test checks on the five daily seeds, or existed only to sample many seeds.

- `BossArenaGenerationTests`: `testArenaKeepsTheSpawnShaftOnEnclosedSeeds`, `testPlacementSucceedsOnThreeHundredSeeds`.
- `CaveStructureTemplateTests`: `testFallbackScanMatchesNaiveFirstFit`, `testFootprintsWereSolidAndDisjoint`,
  `testFormerlyEatenStructuresAreStaticForLongRuns`, `testPassOnlyChangesStructureCells`;
  `testEveryBandPlacesAStructure` became `testBandWithoutAStructureHasNoRoomForOne`.
- Cave generation and replay: `testBoundedGenerationSpotCheck`, `testSingleCourseFinishable`,
  `testCharacterPathfindsThroughTunnels`, `testCorridorWidthFiveByNine`, `testPoolsDoNotDrain`,
  `testEverySeedKeepsItsLava256x128`, the `*Mutation(Control)_42_256x128` tests, the 128x64 and 256x128
  `testLiveReplay` sizes and the 16 `testSpawnBoundsPatrol_*` ranges.
- `CaveRunTests`: the idle tests of the two world sizes became one, `testIdleStaysAtSpawn`, which checks both sizes.
- Others: `testCaveRunSamplePlacesEveryRosteredSpeciesButTheListedGaps`,
  `testCaveRunSupportedSeedsSurviveIncrementalMeasurement`; `testEveryGalleryStartViewShowsItsBandsPockets` became
  `testGalleryViewsShowTheirBandsPockets`.

### Time

Sum of the test times in one whole-suite run with the slow tier, before (2026-12-28) and after (2026-12-29). The
computer's load differed between the two, so the ratios are rough.

| Class | Before | After |
|---|---|---|
| `BossArenaGenerationTests` | 1602 s | 111 s |
| `NestPlacementTests` | 570 s (one test) | 180 s |
| `GeneratedRangedCreatureTests` | 463 s | 169 s |
| `CreatureRosterBreadthTests` | 459 s | 217 s |

### Tradeoffs

- Five worlds a day find a rare bug later than a 300-world sweep would. In return each day tries new worlds.
- A failure can appear on a day whose branch did not cause it. The log names the starting seed, so it can be replayed on
  `main`.

### Verification

- The 35 hosted classes whose seeds changed (`AppleHostTests`) ran on the seed of 2026-12-30 only: 517 of 531 tests
  passed. The other 14 expected values of the old seeds, and those expectations are corrected. The classes run inside
  the app, so one that assumes a particular world can still fail on a later day.
- `scripts/checks.sh --quick` compiles the hosted tests but does not run them; `--full` and the merge do.
- With `main` merged in, `NOIRPX_WARNING_GATE=1 scripts/checks.sh --quick` built the package, the macOS app with its
  hosted tests and the iOS app, with no new warning. 5,373 of 5,374 tests that ran passed. The other,
  `StreamedPregenerationTests/testCacheStaysBoundedAndInsideKeep`, which this goal does not change, ran into its time
  limit at a load of over 250 on 8 cores; run alone it passed three times in about 10 s each.
- After the last corrections to tests and texts, the 14 classes they touch ran on the seed of 2026-12-30 with the slow
  tier: 285 tests, no failure. The commit with the generation fixes also builds without the commits after it.
- A failing test logs `failed in a process with daily worlds: starting seed 5, replay with NOIRPX_WORLD_SEED=5`.

### Showcase

No scenario: the generation fixes turn a few hazard cells into rock, or bury a vault elsewhere, while a cave is made.
Nothing moves or happens that a time-boxed scenario could show, and the scenario worlds are hand-built.
