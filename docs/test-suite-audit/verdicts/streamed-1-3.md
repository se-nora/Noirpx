Nothing was built or run for these verdicts: every code break below is predicted from reading the source, and every saving is an estimate. `W` = the repository root, `T` = `W/Tests/SimulationCoreTests`. Open goals were searched in `W/Goals/Todo`, `Planning` and `InProgress`; `Goals/Blocked` does not exist in this worktree.

## Packet streamed-1

| test or class | verdict | exact action | proof | now/later |
|---|---|---|---|---|
| `StreamedPregenerationTests/testOffOnAndDelayedRunsMatchEveryStep` (79.0 s) | cheaper | In `T/StreamedPregenerationSupport.swift:175` delete the `isSlowTestTierEnabled() \|\|` term and the doc sentence above it about the slow tier (L150-172). The test file is untouched. | The gate sets `NOIRPX_SLOW_TESTS=1` (`W/scripts/checks.sh:574, 620`), which forces a snapshot digest on every one of about 409 steps in 3 modes. The helper's own comment says a digest costs about 20 steps and that the sparse schedule already puts every installed chunk in some digest. Tick, random state, dirty, removed and report are still compared on every step. Lost: a cell difference that heals within 8 steps and leaves no trace in those fields. Estimate 79 s to about 15 s. | now (support file is not on the no-edit list) |
| `StreamedPregenerationTests`, other 8 tests (6.2 s) | keep | none. `testCacheByteCostMatchesDocumentedBound` stays because it pins the figure at `W/docs/interfaces/world-streaming.md:592`. | Only class testing `ChunkPregenerator`; also in the TSan lane, so it is the thread-safety proof. | later |
| `StreamedWorldSlowTests/testFullDescentMeetsCeilingsAndTickBudget` (64.7 s) | keep | none | `world-streaming.md:1490-1504` says the slow tier runs this benchmark and its dwell reasons fail the merge gate. `checks.sh` has no `SimBenchmark --streaming` step, so this test is the only enforcement. Five open goals rely on the benchmark, among them `Goals/Todo/streamed-lava-budget-coverage.md:17` and `Goals/Todo/creature-tick-material-closure-copy.md:47`. | later |
| `StreamedWorldSlowTests/testDifferentPocketMaterialsAreNeverAdjacent` (32.7 s) | cheaper | Change the offsets at `T/StreamedWorldSlowTests.swift:25` from `[0, 1_024, 2_048, 3_072]` to `[0, 2_048]`; fix the doc comment. | Offset 0 keeps the boundary and blend zone; one full-width interior strip (8.4 M cells per band) still exercises the material seam. Removing the seam fails either strip. Boundaries are also covered by `StreamedWorldBlendTests/testZonePocketsOfDifferentOwnersAreNeverAdjacent` and `StreamedBandPaletteTests/testSampledBoundaryPocketMaterialsAreNeverAdjacent`. Lost: two more interior samples of the same rule. Estimate 33 s to 16 s. | later |
| `StreamedWorldSlowTests/testReplayDigestsEqualEveryTick` (15.5 s) | covered | Delete the test. | `StreamedWorldReplayTests/testTwoRunsMatchEveryTick` (4.9 s) runs the same script on 1, 1, 2 and 4 workers. It compares random state, dirty, removed and report every tick, the full snapshot and digest every 16th tick and the last, plus a stored end digest. Break: in the phased step at `W/Sources/SimulationCore/Session/Simulation.swift:2976`, make a unit's result depend on the claiming `iteration`; that test fails on the first tick with two units. Lost: a cell difference between worker counts that heals within 16 ticks and changes no dirty set, random state or report. | later |
| `StreamedWorldSlowTests/testPerCellReferenceMatchesRectsAcrossEveryBoundary` (1.2 s) | keep | none | | later |
| `StreamedWorldPrioritySlowTests/testPriorityReplayDigestsEqualEveryTick` (51.3 s) | covered | Delete the test. | `StreamedWorldPriorityReplayTests/testPriorityTwoRunsMatchEveryTick` (7.7 s): same script, workers 1, 1, 2, 4, the same per-tick fields plus the resident set, stored end digest. Same break and same loss as the row above. Replay and thread safety keep these two default-tier tests and the TSan lane. | now |
| `StreamedWorldPrioritySlowTests/testFullPriorityDescentPasses` (7.4 s) | keep | none | Only full 4,096-tick benchmark of the residency policy the game ships (`StreamedRun.swift:177, 338`); `StreamingPriorityBenchmarkTests` run 100 and 400 ticks only. | now |
| `StreamedRunBodySplashTests/testEntryThrowsExactlyOnceFromEveryHeight` (42.5 s) | cheaper | Leave the sweep (2 materials x 3 depths x 26 heights) as is. In `T/DebrisSaveTestCase.swift` `streamedRun(character:contents:)` (L189-205), supply empty chunks for the whole restored window instead of only the 4 room chunks, so no terrain is generated per run. Sample one run first; if generation is not the cost, keep unchanged. | All tests in the class cost about 0.27 s per run built, which points at the fixture: 165 of 169 chunks are generated terrain that no assertion reads. I do not recommend cutting heights. The Cave Run twins (`CaveRunBodySplashTests`, 18.6 s) sweep the same shared `BodySplash.materialThrows`, but they sit on the mode the owner intends to retire, so this is the sweep that stays. | later (fixture file is on the no-edit list) |
| `StreamedRunBodySplashTests/testReplayMatchesAfterSaveBetweenQueueAndApply` (23.8 s) | keep | none | Only streamed test that saves between queueing and applying a throw and resumes on 4 workers; it is save/resume and worker-count proof for debris. The per-tick digest is the assertion, so thinning it would weaken it. | now |
| `StreamedRunBodySplashTests`, other 4 tests (7.3 s) | keep | none | | now |
| `StreamedWorldBlendTests/testDeeperPaletteShareRisesOnEqualThresholdBoundaries` (8.8 s) | keep | No action here. It pools 32 seeds (`Array(1...32)`), which breaks the five-worlds rule; the other session's pending diff already removes the pool. Check after it lands that it uses at most five `DailyWorld` seeds. | Named in `Goals/Todo/world-biome-variety/streamed-biome-transition-motifs.md:35-36`. | later |
| `StreamedWorldBlendTests/testZonePocketsOfDifferentOwnersAreNeverAdjacent` (13.9 s), `testDeeperOwnerShareRisesAcrossEveryZone` (11.5 s) | keep | none; after the pending diff, check that `DailyWorld.seeds` does not multiply their time. | Only owner-seam and share-gradient proofs for the blend zones. | later |
| `StreamedWorldBlendTests/testTerrainVersionIsFour` (0.000 s) | duplicate | Delete. | `StreamedWorldGeneratorFingerprintTests` asserts the same constant at `T/StreamedWorldGeneratorFingerprintTests.swift:73`. Break: set `terrainVersion` to 5 in `StreamedWorldGenerator.swift:48`; that test fails. No time saved. | later |
| `StreamedWorldBlendTests`, other 6 tests (2.8 s) | keep | none. `testCellsOutsideBlendZonesMatchPinnedFingerprint` is stored output with 2 recorded seeds, which the rule allows. | | later |

## Packet streamed-2

| test or class | verdict | exact action | proof | now/later |
|---|---|---|---|---|
| `StreamedCreaturesTests/testSettledSkipMatchesFullPassOverScriptedRunTicks` (13.8 s) | keep | none | The settled skip is shipping behaviour; `testForceFullPopulationPass()` (`StreamedRun.swift:552`, `StreamedCreatures.swift:355`) exists only so this test can compare it with the full pass. This is the only proof on the whole run path (fight, death, no creatures). | now |
| `StreamedCreaturesTests/testSettledSkipMatchesFullPassOverScriptedSteps` (9.1 s) | keep | none | Same optimisation on bare population steps, a different path from the run script. Break either one detects: make the skip also skip a creature that is not settled. | now |
| `StreamedCreaturesTests`, other 18 tests (4.0 s, all under 0.9 s) | keep | none | | now |
| `StreamedRunTests/testRunFollowsPriorityPolicy` (3.1 s) and `testPriorityRunKeepsGrownViewResident` (2.7 s) | cheaper | Merge into one test at `T/StreamedRunTests.swift:695-749`: one run per `ResidencyScript`, asserting on each tick both the grown-view residency and the keep-gap, install-cap and load-gap checks, then the start-set, peak and moved-distance checks. No assertion is dropped. | Both build the identical run (same seed, start, camera, `ScriptDriver`) and advance it the same ticks; only the per-tick assertions differ. Estimate about 2.7 s saved. | later |
| `StreamedRunTests/testFocusPolicyGrownViewHoleCount` (1.7 s) | keep | none | It pins the focus-radius policy, which the game does not use (in Sources only `StreamingBenchmark.swift:545, 567, 687, 696` calls it). It stays because the gated benchmark and `W/PLAN.md:89` and `world-streaming.md:941` rest on that policy. | later |
| `StreamedRunTests`, other 16 tests (13.5 s, each under 3 s) | keep | none | The pending diff rewrites `GalleryController`, `testStoreRoundTripThroughSession` and `testGalleryWalk` call sites; judge again only if their times change. | later |

## Packet streamed-3

| test or class | verdict | exact action | proof | now/later |
|---|---|---|---|---|
| `StreamedRunVitalsTests/testDeadRunResumes` (6.9 s) | keep | none | Only test that a restored dead run keeps ticking like the saved one under held input. `testDeadRunRoundTrips` builds the same fixture in 0.7 s, so about 6 s is the 60 ticks of `stateDigest` on two runs; that digest is the assertion. | later |
| `StreamedRunVitalsTests/testDamagedLivingRunRoundTrips` (6.7 s) | keep | none | Only resume test with health below full (98,000); `StreamedRunSaveResumeTests/testResumeMatchesUninterruptedRun` was not seen to damage the run in the part I read. Same cost shape as above. | later |
| `StreamedRunVitalsTests`, other 12 tests (4.8 s) | keep | none | | later |
| `StreamedWitchHatTests/testAHatSheNeverMeetsReturnsAfterEighteenHundredTicks` (4.9 s) | keep | none | 1,800 is the production constant; the test checks the hat is off on every tick before it and on at it. Shortening would need a test hook in shipping code. | now |
| `StreamedWitchHatTests/testAHatThatIsOffChangesNoDigestAndNoSave` (3.9 s) | keep | none | Proves the hat is outside the digest and the save on each of 40 ticks; this is the replay and save compatibility proof for the feature. | now |
| `StreamedWitchHatTests`, other 10 tests (5.6 s) | keep | none | `testEqualRunsGiveEqualHatsOnEveryTick` is the hat's determinism test. | now |
| `StreamedWitchCollapseTests/testTheCollapseChangesNoStreamedDigestOrSave` (8.1 s) | keep | none | Only proof that a collapsing body changes neither digest nor save on any step. A leak only in the middle of a collapse would pass a check of the first and last step, so the per-step compare stays. | now |
| `StreamedWitchCollapseTests`, other 6 tests (5.4 s) | keep | none | | now |

Not checked: how far `WitchHatRunTests` (9.3 s) and `WitchCollapseTests` (17.2 s) overlap these two classes beyond shared test names. They are in other packets and on the no-edit list.

## Totals (estimates)

| change | saving | when |
|---|---|---|
| Sparse digest in the pregeneration helper | about 64 s | now |
| Delete `testPriorityReplayDigestsEqualEveryTick` | 51 s | now |
| Delete `testReplayDigestsEqualEveryTick` | 15 s | later |
| Halve the pocket strips | about 16 s | later |
| Body-splash fixture without generated terrain | up to about 35 s, unmeasured | later |
| Merge the two residency-script tests | about 3 s | later |

## Every test in batch streamed-1

Added to the report so that each grouped row above names its tests.

- StreamedWorldSlowTests, keep: testFullDescentMeetsCeilingsAndTickBudget, testPerCellReferenceMatchesRectsAcrossEveryBoundary
- StreamedWorldSlowTests, cheaper: testDifferentPocketMaterialsAreNeverAdjacent
- StreamedWorldSlowTests, covered: testReplayDigestsEqualEveryTick
- StreamedPregenerationTests, cheaper: testOffOnAndDelayedRunsMatchEveryStep
- StreamedPregenerationTests, keep: testCacheStaysBoundedAndInsideKeep, testIdleWorkersServeNextStepFromCache, testCacheInstallsKeepCreatureSpawnPlansUntilEviction, testStalledWorkersNeverBlockSteps, testLateWorkerResultIsDiscardedAndTickGenerates, testPregenerationIsOnByDefault, testReleasingWorldStopsWorkers, testCacheByteCostMatchesDocumentedBound
- StreamedRunBodySplashTests, cheaper: testEntryThrowsExactlyOnceFromEveryHeight
- StreamedRunBodySplashTests, keep: testReplayMatchesAfterSaveBetweenQueueAndApply, testFailedStepQueuesNoThrow, testJumpShortDropAndLongFallSplashWaterAndOil, testFatalLandingAndDeadCharacterThrowNothing, testHardSandLandingThrowsBesideFeet
- StreamedWorldPrioritySlowTests, covered: testPriorityReplayDigestsEqualEveryTick
- StreamedWorldPrioritySlowTests, keep: testFullPriorityDescentPasses
- StreamedWorldBlendTests, keep: testZonePocketsOfDifferentOwnersAreNeverAdjacent, testDeeperOwnerShareRisesAcrossEveryZone, testDeeperPaletteShareRisesOnEqualThresholdBoundaries, testBlendZonesStayWithinActingBudget, testRectPathMatchesReferenceInBlendZones, testCellsOutsideBlendZonesMatchPinnedFingerprint, testOwnerNoiseStepBetweenNeighboursIsAtMost2304, testBoundaryMovesAtMostOneRowPerColumn, testBlendWeightRisesFromZeroToFullAcrossTheZone
- StreamedWorldBlendTests, duplicate: testTerrainVersionIsFour

## Every test in batch streamed-2

Added to the report so that each grouped row above names its tests.

- StreamedCreaturesTests, keep: testSettledSkipMatchesFullPassOverScriptedRunTicks, testSettledSkipMatchesFullPassOverScriptedSteps, testCreaturesStayInSimulatedChunksWhileStreaming, testKilledBroodmawSplitsAndTheRunRoundTrips, testContactDeathDropsQueuedWrites, testCreaturesStayFrozenAfterCharacterDies, testSplitSpawnsFewerChildrenAtTheCreatureCap, testCreatureDamagedRunRoundTrips, testKilledRecordForgetsOldestKill, testRestoreDropsCreaturesAndRepopulatesFromPlan, testCreatureBlastHurtsAndBlocksSaveWhileQueued, testCastSpellKillsCreature, testKilledSpawnDoesNotReturn, testCreatureLeavingSimulatedChunksReturnsFromPlan, testCrawlerBitesCharacter, testMaterialDeathDropsQueuedWrites, testPaintedBlastDoesNotDamageStreamedCharacter, testWanderedCreatureKeepsIdentityAndIsNotRespawned, testDisabledPopulationSpawnsNothing, testPopulationMatchesPlanOfSimulatedChunks
- StreamedRunTests, cheaper: testRunFollowsPriorityPolicy, testPriorityRunKeepsGrownViewResident
- StreamedRunTests, keep: testStoreRoundTripThroughSession, testGalleryWalk, testFocusStepNeverExceedsDeclaredSpeed, testFocusPolicyGrownViewHoleCount, testDescentCrossesThreeGenerationChunks, testCastChangesOnlyResidentChunks, testGalleryStartNamesItsBand, testBottomEdgeStartKeepsOnlyInWorldChunks, testAdvanceRejectsStaleResidencyAndKeepsRun, testPaintNonResidentDropsAndChangesNothing, testBiomeNameFollowsTheCharacterAcrossBoundaryOne, testResidencyMaskSemantics, testFocusClampsAtWorldEdges, testSpawnOnPadInsideSpawnRoomAndResident, testInvalidStartsThrow, testPaintResidentAppearsNextSnapshot, testFastestCharacterMovesStayWithinFocusSpeed

## Every test in batch streamed-3

Added to the report so that each grouped row above names its tests.

- StreamedRunVitalsTests, keep: testDeadRunResumes, testDamagedLivingRunRoundTrips, testDeadRunWritesNothing, testNonResidentLavaIsNoHazard, testThrowingStepChangesNoVitalsOrOwnerBody, testDeadRunRoundTrips, testDeadCharacterIgnoresInputsAndKeepsVitals, testFallParityWithCaveRun, testOwnerBodyCellsFollowCharacter, testSafeFallCostsNoHealth, testLethalFirstTickLavaParity, testLavaPocketDamagesEveryTickThenStopsAfterRemoval, testFirePocketDamagesAtTheFlatRateAndSetsFireCause, testAcidPocketDamagesPerCellAndSetsAcidCause
- StreamedWitchHatTests, keep: testAHatSheNeverMeetsReturnsAfterEighteenHundredTicks, testAHatThatIsOffChangesNoDigestAndNoSave, testEqualRunsGiveEqualHatsOnEveryTick, testTheHatRestsOnTheSideAwayFromTheBlast, testALethalBlastLeavesTheHatOffUntilTheCollapseIsOverWhileTheWorldGoesOn, testABlastThatReachesHerFreesTheHatAndOneJustShortDoesNot, testMeetingTheHatReturnsItFromTheThirtiethTickOnAndTheNextBlastFreesItAgain, testRestartAndRestoreWearTheHat, testFlyingToANonResidentChunkReturnsTheHat, testAHatOutsideTheSimulatedChunksReturns, testEnteringASanctuaryReturnsTheHat, testHerOwnBlastFreesTheHat
- StreamedWitchCollapseTests, keep: testTheCollapseChangesNoStreamedDigestOrSave, testTwoRunsCollapseIdentically, testNoJointEntersAChunkThatIsNotResident, testACollapseStepAllocatesNothing, testABlastEventChangesNothing, testAdvanceCollapseLeavesTheStreamedWorldAlone, testStreamedDeathReleasesOnce
