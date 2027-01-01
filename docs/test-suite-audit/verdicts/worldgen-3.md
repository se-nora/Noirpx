# worldgen-3: Fable verdicts. Recorded only: carry out later.

Judge: Fable, 2027-01-01. Nothing here was carried out in this pass; follow-up `test-suite-apply-judged-batches`.
35 tests: keep 28, duplicate 3, cheaper 2, covered 1, low value 1. No `duplicate` or `covered` row is proved by a
deliberate break yet; that proof comes before the test is deleted.

## worldgen-3

| test | verdict | covering_test | what_is_lost | change | reason |
|---|---|---|---|---|---|
| SimulationCoreTests.CaveWorldGenTests/testRosterBiomesGenerateConnectedWorlds | duplicate | SimulationCoreTests.CaveRunLevelTransitionTests/testConnectivityAllBiomes (also SimulationCoreTests.CaveStructureTemplateTests/testSpawnReachesGoal) | - | - | Same daily seed, levels 1 to 8, 256x128 roster config and 4-neighbour flood as the covering test, so keep exactly one of the pair; break: a roster biome walls the goal off from the spawn. |
| SimulationCoreTests.CaveWorldGenTests/testRosterBiomesHaveDistinctDigests | keep | - | - | - | Only test that fails when two roster biomes generate the same run. |
| SimulationCoreTests.CaveWorldGenTests/testRosterBiomesPlaceDescents | keep | - | - | - | Only check that every roster biome places a descent at 256x128, for 0.6s. |
| SimulationCoreTests.CaveWorldGenTests/testCollapsedMineGeneration | keep | - | - | - | Holds the collapsed mine hazard, spawn and goal checks and is the survivor of its duplicate. |
| SimulationCoreTests.CaveWorldGenTests/testCorridorAndChamberSizes | low value | - | A check that each of six band configs gives, in four of five worlds, one open component 5 cells across and one of 15x15 with 225 cells. | - | Since the cavern-first layout every world is one cavern of about 70% open cells, so 30 generated worlds meet thresholds only a nearly solid world could miss. |
| SimulationCoreTests.CaveWorldGenTests/testSealHazardsAfterWideTunnels | duplicate | SimulationCoreTests.CaveWorldGenTests/testCollapsedMineGeneration | - | - | Same generator call and same hazardCount > 0 assertion; break: hazard sealing removes all lava, acid and gunpowder from the collapsed mine world. |
| SimulationCoreTests.CaveWorldGenTests/testCavernClearanceMeetsCharacter | keep | - | - | - | Only full-size check of body fit and reachability on all five daily seeds for the default bands. |
| SimulationCoreTests.CaveWorldGenTests/testCavernLayoutKeepsBodyClearance | keep | - | - | - | Central guarantee that every open layout cell has body clearance and the fitting space is one component. |
| SimulationCoreTests.CaveWorldGenTests/testCavernOpenShareStaysNearBaseline | keep | - | - | - | Only upper bound on open share, so it is the one test that fails if clearance is won by emptying the level. |
| SimulationCoreTests.CaveWorldGenTests/testCavernLayoutIsDeterministic | covered | SimulationCoreTests.CaveWorldGenTests/testDeterminismSpotCheck (level 3 also by SimulationCoreTests.CaveStructureTemplateTests/testPinnedStructureWorldFingerprints) | - | - | It calls cavernLayout() twice on one generator value; break: the layout draws from a source that differs between calls, which makes two generate() runs of one seed differ at 256x128 and 1024x512. |
| SimulationCoreTests.CaveWorldGenTests/testNeighbouringShaftSegmentsShareClearance | keep | - | - | - | Only check that consecutive descent segments overlap by a body's clearance. |
| SimulationCoreTests.CaveWorldGenTests/testBodyFitsSpawnAndStartingShaft | keep | - | - | - | Only test that the real body fits at the spawn and can reach the end of the starting shaft in generated worlds. |
| SimulationCoreTests.CaveWorldGenTests/testCavernAreaRatio | keep | - | - | - | Only full-size check of open ratio and body fit in the final world of each of the eight biomes, one world per level. |
| SimulationCoreTests.CaveWorldGenTests/testVaultsAreSealedRewards | keep | - | - | - | Distinct vault rule at 0.2s, and the open goal cave-run-magic-liquid-vaults-stay-sealed plans to build on it. |
| SimulationCoreTests.GeneratedRangedCreatureTests/testGeneratedCaveRunsPlaceRangedKindsFromLevelThree | cheaper | - | Nothing asserted is lost, only the separate test name. | Move the ranged assertions into the loop of CreatureRosterBreadthTests/testCaveRunsPlaceABroadRosterAtEveryLevel, then delete this test. Those assertions are: none at levels 1 and 2, at least one per seed at levels 3 to 8, and each rostered ranged kind placed for some seed. | The breadth test already builds the identical 40 full-size runs (five daily seeds, eight levels, slow tier) and reads run.creatures, so the 141.5s here is the same world generation done twice. |
| SimulationCoreTests.GeneratedRangedCreatureTests/testSeed253Level6BurstbackShootsPlayerByTick27 | keep | - | - | - | Only end-to-end proof that a generated ranged creature hits the player, and its one pinned seed belongs to a recorded outcome, which the daily-seed rule allows. |
| SimulationCoreTests.CaveStructureTemplateTests/testEveryBiomePlacesItsKind | keep | - | - | - | Distinct placement rule on the shared cached worlds. |
| SimulationCoreTests.CaveStructureTemplateTests/testFootprintsReplaceRockOrHazardsAndAreDisjoint | keep | - | - | - | Distinct footprint rule on the shared cached worlds. |
| SimulationCoreTests.CaveStructureTemplateTests/testClearanceFromSpawnAndGoal | keep | - | - | - | Distinct safety-distance rule on the shared cached worlds. |
| SimulationCoreTests.CaveStructureTemplateTests/testSeedDeterminism | keep | - | - | - | Fresh-generator determinism with structures placed, plus the check that seeds place different structures, for 0.2s. |
| SimulationCoreTests.CaveStructureTemplateTests/testFinalGridHoldsTemplate | keep | - | - | - | Only check that the final world holds each template cell for cell. |
| SimulationCoreTests.CaveStructureTemplateTests/testSpawnReachesGoal | keep | - | - | - | Holds reachability with and without structures and covers the roster connectivity duplicate. |
| SimulationCoreTests.CaveStructureTemplateTests/testPinnedStructureWorldFingerprints | keep | - | - | - | Stored fingerprints are the cross-process determinism anchor for structure worlds, with one recorded seed. |
| SimulationCoreTests.CaveStructureTemplateTests/testPassOnlyChangesStructureCellsAndHazards | keep | - | - | - | Stored pre-pass fingerprints prove the structure pass touches only its own cells, with two recorded seeds. |
| SimulationCoreTests.CaveStructureTemplateTests/testStructuresAreStatic | cheaper | - | The 120-tick reading for the daily seed, which is read at tick 600 instead, so a change that reverted in between would be missed. | Loop over DailyWorld.seeds.dropFirst(), because testStructuresAreStaticForLongRuns already runs DailyWorld.seed on all eight levels for 600 ticks with the same helper. | Eight of its 40 simulations repeat the first 120 ticks of the long-run test on the same cached worlds. |
| SimulationCoreTests.CaveStructureTemplateTests/testStructuresAreStaticForLongRuns | keep | - | - | - | Only long-horizon check that structure cells do not move. |
| SimulationCoreTests.CaveStructureTemplateTests/testMarginIsFreeOfHazards | keep | - | - | - | Distinct hazard-margin rule on the shared cached worlds. |
| SimulationCoreTests.CaveStructureTemplateTests/testTemplateTableIsWellFormed | keep | - | - | - | Instant data check of the template table. |
| SimulationCoreTests.CaveStructureTemplateTests/testStructureKindMatchesMotifs | keep | - | - | - | Instant roster data check. |
| SimulationCoreTests.CaveStructureTemplateTests/testWithoutStructuresCopiesEveryBandField | keep | - | - | - | Free guard that stops the stripped-world helper silently dropping a new band field and corrupting the pinned comparisons. |
| SimulationCoreTests.CaveStructureTemplateTests/testBandWithoutAStructureHasNoRoomForOne | keep | - | - | - | Only check that a band goes without a structure only when none fits. |
| SimulationCoreTests.CaveStructureTemplateTests/testDigestVersionIs24 | duplicate | SimulationCoreTests.CaveWorldGenTests/testShaftDeterministicReplayAndDigestVersion (SimulationSnapshot.digestVersion) and SimulationCoreTests.SanctuarySaveFixtureTests/testCaveRunSaveBytesAndDigestsMatchPins (SaveCodec.digestVersion) | - | - | Both constants are asserted equal to 24 by the covering tests and by several others; break: bump either constant to 25. |
| SimulationCoreTests.CaveStructureTemplateTests/testDefaultConfigPlacesNoStructures | keep | - | - | - | Instant negative test for the default config. |
| SimulationCoreTests.CaveStructureTemplateTests/testGridsBelowMinimumSideGetNoStructures | keep | - | - | - | Instant boundary test for the minimum grid size. |
| SimulationCoreTests.CaveStructureTemplateTests/testSearchMatchesNaiveFirstFit | keep | - | - | - | Checks the placement search against a naive reference on synthetic grids. |
