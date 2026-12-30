# worldgen-1: Fable verdicts (trial batch). All three files are on the boss-arena-daily-seeds list: carry out later.

## BossArenaGenerationTests (505 s)
- testPlacementSucceedsOnThreeHundredSeeds (291 s): covered; delete (as the pending diff does). Covering: testEverySeedHasOneArenaAndRepeats. Lost: 300-seed sample. Proof: BossArenaPlacer.stamp returns nil always; covering test fails.
- testArenaKeepsTheSpawnShaftOnEnclosedSeeds (77 s): cheaper; drop 45 pinned seeds, add a synthetic-grid placer test (solid 1024x512, enclosed body-sized spawn pocket, goal pocket, one keep-out in `excluded`; assert arena placed, no excluded cell changed, body reaches inside door). Fallback if the grid cannot place: covered by testArenaKeepsTheSpawnShaft. Proof: BossArenaPlacer.swift:225 carvable ignores keptOut; new test fails.
- testEverySeedHasOneArenaAndRepeats, testDoorIsReachableFromTheBottomRow, testClosedDoorSealsTheArena, testOpenRouteFromSpawnToDoorAndGoal, testArenaMatchesTheTemplateAndOverlapsNothing: keep; five daily seeds.
- testArenaKeepsTheSpawnShaft: keep; five daily seeds; drop the .cap/.openCave kind assertions on seeds 11, 271, 274, 282.
- testNoLooseMaterialBesideTheDoor (10 s): cheaper; move the 12-cell loop into testArenaMatchesTheTemplateAndOverlapsNothing. Proof: stamp .sand on doorstep cells; merged test fails.
- testArenaKeepsSpawnGoalVaultsAndStructures (9 s): cheaper; generate one DailyWorld.seed world itself, not Self.worlds.first. Proof: shift goal after placement; fails.
- testFlagOffLeavesEveryLevelWithoutAnArena (6 s): cheaper; drop the 8-level loop, assert arena == nil and no sanctuaryWall on the flag-off level-8 world of the test above. Proof: CaveWorldGenerator.swift:575 `if true`; fails.
- testTooSmallWorldHasNoArena: keep; seed 42 -> DailyWorld.seed.
- six 0.001 s tests: keep.

## CreatureRosterBreadthTests (204 s)
- testCaveRunSamplePlacesEveryRosteredSpeciesButTheListedGaps (142 s): cheaper; treat as stored output: sampleSeeds [42,1,2,3,4], re-record caveRunRowGaps and the docs matrix (CreatureDocumentationTests.swift:98 reads it), keep assertions; 72 runs -> 40. Named in Goals/Todo/cave-run-creature-habitat-gaps.md:43. Fallback if not stored output: daily-seed form, delete caveRunRowGaps and docs gap marks, reword the goal line. Proof: break "inSlime" handling or add a level-4 rule stranding crystalstalker; fails on the gap table.
- testSameSeedRunsMatchAtEveryLevel (45 s): cheaper; DailyWorld.seed, 512x256, add XCTAssertFalse(first.creatures.isEmpty). Proof: a level species reads a per-process value; fails. Also print placed species per level at both sizes. (Relied on by Goals/Todo/starting-run-cache-hosted.md:193.)
- testLevelOneAddsOnlyHarmlessCreaturesToMain (17 s): cheaper; species half static on roster(level: 1); move "at most 3 attackers" into the sweep's level-1 iteration. Update cave-run-creature-habitat-gaps.md:44. Proof: add a damaging species to level 1 (static half fails); crawler budget 6 (sweep check fails). Needs a daily-seed measurement: static budget is 7 (CaveBiomeRoster.swift:75-78).
- testEverySpeciesIsDistinct, testEffectiveBudgetsStayWithinTheGlobalCap, testNoTwoBiomesHoldTheSameSpecies, testRostersAndSplitsReachNineteenSpecies: keep.

## NestPlacementTests (169 s)
- testFullMatrixOneToFiveValidNests (167 s): cheaper; one full-size world per level (DailyWorld.seeds[(L-1)%5]), drop assertKinds. Proof: remove minimumSpawnDistance guard (this and testExclusionZones fail); site scan skips one biome's bands (fails with 0 nests). generateNestSpawns has no production caller.
- testPlacementValidity: keep, five daily seeds. testDeterminism: keep (stored output). testExclusionZones, testMaxNestsPerLevel, testBiomeVariation, testBiomeNameChangesNests, testSmallWorldAndEmptyRoster, testConfigTable: keep.
- testPlacementTime: low value; delete (asserts nothing).

## Every test in this batch

Added to the report so that each grouped row above names its tests.

- BossArenaGenerationTests, covered: testPlacementSucceedsOnThreeHundredSeeds
- BossArenaGenerationTests, cheaper: testArenaKeepsTheSpawnShaftOnEnclosedSeeds, testNoLooseMaterialBesideTheDoor, testArenaKeepsSpawnGoalVaultsAndStructures, testFlagOffLeavesEveryLevelWithoutAnArena
- BossArenaGenerationTests, keep: testDoorIsReachableFromTheBottomRow, testClosedDoorSealsTheArena, testEverySeedHasOneArenaAndRepeats, testArenaKeepsTheSpawnShaft, testOpenRouteFromSpawnToDoorAndGoal, testArenaMatchesTheTemplateAndOverlapsNothing, testTooSmallWorldHasNoArena, testBossAndAddBodiesStandInOpenCells, testFullChargeClimbsAtLeastTheSearchBudget, testTemplateGeometryInBothOrientations, testConnectorKeepOutGeometry, testContainsBodyNeedsTheWholeBodyInside, testNoFreePositionLeavesTheGridUnchanged
- CreatureRosterBreadthTests, cheaper: testCaveRunSamplePlacesEveryRosteredSpeciesButTheListedGaps, testSameSeedRunsMatchAtEveryLevel, testLevelOneAddsOnlyHarmlessCreaturesToMain
- CreatureRosterBreadthTests, keep: testEverySpeciesIsDistinct, testEffectiveBudgetsStayWithinTheGlobalCap, testNoTwoBiomesHoldTheSameSpecies, testRostersAndSplitsReachNineteenSpecies
- NestPlacementTests, cheaper: testFullMatrixOneToFiveValidNests
- NestPlacementTests, keep: testPlacementValidity, testBiomeVariation, testExclusionZones, testMaxNestsPerLevel, testBiomeNameChangesNests, testDeterminism, testSmallWorldAndEmptyRoster, testConfigTable
- NestPlacementTests, low value: testPlacementTime
