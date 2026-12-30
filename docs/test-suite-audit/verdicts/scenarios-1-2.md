Paths: `T/` = `Tests/SandboxScenariosTests/`, `S/` = `Sources/`. I ran no build, test or scratch break: every proof is by reading, and each break below still has to be run before a deletion lands. None of the 12 files is on the no-edit list, so everything is "now". P1 and P2 are defined after the tables.

## Packet scenarios-1

| test or class | verdict | exact action | proof | now/later |
|---|---|---|---|---|
| `ScenarioCaptureTests/testRenderStreamsCeilHalfDurationFramesAndKeepsTheFingerprint` (128.6 s) | cheaper | Run the 320x180 render and its two asserts only for the first `.cave` and the first `.streamed` scenario of `SandboxCatalog.all`. Keep the `endStateFingerprint` run and the 160x90 render for all 58. | `S/GamePresentation/FixtureViewport.swift:70-74`: columns and rows depend only on aspect ratio and `longEdgeCells`. 160x90 and 320x180 therefore show the same cells and chunks; the second pass differs only in pixel scale. Estimated saving about 55 s (58 plain runs cost 11.5 s in the fingerprint test, so the two renders are about 117 s). | now |
| `ScenarioCaptureTests/testWatchdogFailsARenderWhoseFFmpegNeitherReadsNorExits` (10.3 s) | keep | none | It is the only test of the guard that stops the other ffmpeg tests hanging. Two open goals name it and quote its 5 s limit: `Goals/Todo/scenario-capture-watchdog-outside-sigkill/scenario-capture-watchdog-outside-sigkill.md:21` and `scenario-capture-stub-death-evidence.md:18,27`. | now |
| `ScenarioCaptureTests`, other 32 tests (14.6 s) | keep | none | The four ffmpeg-failure tests differ by stub mode and by `--frames`, so they take different paths. | now |
| `StreamedFallDeathTests/testTwoFreshRunnersEndEqual` (73.5 s) | cheaper | Move the `stateDigest` assert out of the `while` loop to directly after it; leave the other asserts. | The cost is hashing every resident cell twice per tick for 442 ticks; a plain run of this scenario is about 1.7 s (`testFallKillsAtTheMeasuredTick`). `stateDigest` holds `usedSanctuaries` and debris, which the fingerprint omits (`S/SandboxScenarios/SandboxFingerprint.swift`, `S/SimulationCore/Session/StreamedRun.swift:130-143`), so it is not fully covered. Only the first-differing-tick message is lost. Estimated 73.5 s to about 4 s. | now |
| `StreamedFallDeathTests/testEveryCapturedFollowViewIsResident` (2.1 s) | covered | delete | P2 | now |
| `StreamedFallDeathTests`, other 3 tests | keep | none | The caption test is the only health-caption check on the streamed render path; the `ScenarioCaptureTests` one uses a cave scenario. | now |
| `StreamedFallThenHazardTests/testTwoFreshRunnersEndEqual` (60.1 s) | cheaper | Same move of the `stateDigest` assert to after the loop. | Same as fall death, 388 ticks. Estimated about 3 s. | now |
| `StreamedFallThenHazardTests/testFingerprintIsRecorded` | covered | delete | `ScenarioFingerprintTests/testCommittedFingerprintsMatchEveryCatalogScenario` reads `<id>.txt` for every catalog id. Break: delete `Tests/ScenarioFingerprints/streamed-fall-then-hazard.txt`; `recorded` is nil and the assert fails. | now |
| `StreamedFallThenHazardTests`, other 2 tests | keep | none | Measured-tick acceptance that AGENTS.md requires per scenario. | now |
| `StreamedBandBoundaryTests/testTwoFreshRunnersEndEqual` (40.0 s) | covered | delete | P1 | now |
| `StreamedBandBoundaryTests/testEveryCapturedFollowViewIsResident` | covered | delete | P2 | now |
| `StreamedBandBoundaryTests/testDescentCrossesTheSanctuaryAndShowsBothBiomesAtTheMeasuredTicks` | keep | none | | now |
| `StreamedSanctuaryCrossingTests/testTwoFreshRunnersEndEqual` (41.4 s) | covered | delete | P1. It compares `snapshot.digest`, so it never checked `usedSanctuaries` either. | now |
| `StreamedSanctuaryCrossingTests/testEveryCapturedFollowViewIsResident` | covered | delete | P2 | now |
| `StreamedSanctuaryCrossingTests/testCharacterRestsInTheSanctuaryAndLeavesAtTheMeasuredTicks` | keep | none | | now |

## Packet scenarios-2

| test or class | verdict | exact action | proof | now/later |
|---|---|---|---|---|
| `StreamedLavaBandTests/testTwoFreshRunnersEndEqual` (27.6 s) | covered | delete | P1 | now |
| `StreamedLavaBandTests/testEveryCapturedFollowViewIsResident` | covered | delete | P2 | now |
| `StreamedLavaBandTests/testSeedIsTheFirstWhoseWidestCameraShowsLavaUnhurt` (1.1 s) | cheaper | Delete `lowerSeedInjuries` and its loop over seeds 1 and 2. Keep the seed 3 loop and the two closing asserts. Rename to `testWidestCameraShowsLavaUnhurt`. Trim "first seed ... seeds 1 and 2" from `S/SandboxScenarios/Scenarios/StreamedLavaBand.swift:6-7`. | The loop pins how two unused worlds hurt a character (a fall at tick 40, a shot at tick 47). No shipped behaviour depends on 3 being the first such seed, and the name and table appear only in this file. It will break on any world or creature change, including the pending edits to `StreamedWorldGenerator.swift`. Lost: the provenance of the seed choice. | now |
| `StreamedLavaBandTests/testLavaComesIntoViewAtTheMeasuredTickAndStays` | keep | none | | now |
| `StreamedBiomeTransitionTests/testTwoFreshRunnersEndEqual` (27.7 s) | covered | delete | P1 | now |
| `StreamedBiomeTransitionTests/testEveryCapturedFollowViewIsResident` | covered | delete | P2 | now |
| `StreamedBiomeTransitionTests/testCharacterCrossesTheZoneWithBothBiomesInViewAtTheMeasuredTicks` | keep | none | | now |
| `GuideCorridorDescentTests/testTwoFreshRunnersEndEqual` (20.5 s) | covered | delete | P1. Its extra `installsAfterStart` equality is asserted by `StreamedSandboxRunnerTests/testTwoFreshRunnersMatchFingerprintAndDigest` on its fixture scenario. | now |
| `GuideCorridorDescentTests/testEveryCapturedFollowViewIsResident` | covered | delete | P2 | now |
| `GuideCorridorDescentTests/testStreamedCaptureCompositesDepthReadout` (8.3 s) | keep | none | The only pixel-exact check of the streamed capture path at the shipping video size. The render under test has to run in full, so sampling frames would save little. | now |
| `GuideCorridorDescentTests`, other 3 tests | keep | none | | now |
| `ScenarioCaptureLightingTests/testCatalogSweepReportsFrameLightSourceKinds` (11.5 s) | keep | none | `Goals/Todo/projectile-impact-light-publication.md:63-65` plans to replace its `magic == []` anchor and update its blast-flash check. Its cost is one catalog run. | now |
| `ScenarioCaptureLightingTests/testLavaMeetsWaterLitCellsMatchTheFixturePathOnEveryFrame` (9.1 s) | cheaper | Do the frame's checks only when `frames % 4 == 0` or the runner is finished; `frames` still counts every captured frame. Rename `...OnSampledFrames`. | Both paths are pure functions of the same snapshot, character and creatures, and the test itself does four light passes on each of 243 frames. About 61 varied states still prove the wiring is equal. Lost: a difference that shows on fewer than four consecutive frames. Estimated 9.1 s to about 2.5 s. | now |
| `ScenarioCaptureLightingTests`, other 6 tests | keep | none | The goal's acceptance at `:83` names `testExplosionFlashTickTenLightsOnlyWithinTheSpellLightReach`. | now |
| `StreamedLitBackgroundTests/testTwoFreshRunnersEndEqual` (15.1 s) | covered | delete | P1 | now |
| `StreamedLitBackgroundTests/testEveryCapturedFollowViewIsResident` | covered | delete | P2 | now |
| `StreamedLitBackgroundTests/testBothBiomeBackgroundsAndTheSweepingLightAppearAtTheMeasuredTicks` | keep | none | | now |
| `StreamedTerritoryPatrolScenarioTests/testTwoFreshRunnersEndEqual` (15.7 s) | cheaper | Move the `stateDigest` assert to after the loop. | Same reason as fall death. The class itself is named in no open goal; `Goals/Planning/territorial-patrol-real-terrain.md:20` names only the scenario id (the packet's `Todo/...:70` path does not exist in this worktree). Estimated about 1 s. | now |
| `StreamedTerritoryPatrolScenarioTests/testEveryCapturedFollowViewIsResident` | covered | delete | P2 | now |
| `StreamedTerritoryPatrolScenarioTests/testMemberPatrolsFarFromTheCharacter` | keep | none | | now |
| `StreamedGoldPickupTests/testTwoFreshRunnersEndEqual` (11.1 s) | cheaper | Move the `stateDigest` assert to after the loop; keep the `runGold`, `pickups` and fingerprint asserts. | `runGold` and `pickups` are in neither the fingerprint nor `stateDigest`, so this is the only scenario-level check of them. Estimated under 1 s. | now |
| `StreamedGoldPickupTests/testEveryCapturedFollowViewIsResident` | covered | delete | P2 | now |
| `StreamedGoldPickupTests/testKillDropsGoldTheCharacterWalksOverAndCollects` | keep | none | | now |

## Proof keys

**P1 (six deleted `testTwoFreshRunnersEndEqual`).**
- **Covering tests:** `ScenarioFingerprintTests/testCommittedFingerprintsMatchEveryCatalogScenario` compares a fresh run of every catalog scenario with a committed constant. `ScenarioCaptureTests/testRenderStreamsCeilHalfDurationFramesAndKeepsTheFingerprint` adds further fresh runs of each scenario in one process, all required to end on one fingerprint.
- **Why it is the same proof:** the streamed fingerprint hashes `snapshot.digest`, position, tick, health, outcome and creatures. That is everything these six compare at the end except non-position character fields.
- **Why it is stronger:** two runners in one process share Swift's per-process hash seed, so the deleted tests cannot see iteration-order nondeterminism. The committed constant can.
- **Per-tick guarantee stays:** `StreamedSandboxRunnerTests/testTwoFreshRunnersMatchFingerprintAndDigest`, plus core tests such as `StreamedRunReplayTests/testEveryBandReplaysWithItsCreatures`.
- **Break to run:** in `S/SandboxScenarios/StreamedSandboxRunner.swift:44`, change `seed: scenario.seed` to `seed: scenario.seed ^ UInt64.random(in: 1...UInt64.max)`. The fingerprint test must fail for each of the six ids, and the render test at `small.finalFingerprint == endState`.

**P2 (nine deleted `testEveryCapturedFollowViewIsResident`).**
- **Covering test:** the same render test asserts `framesWithUnloadedChunks == 0` for every streamed scenario. `S/CaptureComparison/ScenarioRender.swift:117-128` evaluates the same expression on the same frames: `streamedViewport(...).visibleChunks` minus `run.residentChunks`.
- **Why the three sizes add nothing:** 800x450, 320x180 and 160x90 are all 16:9, so they give one viewport.
- **Frame count:** asserted there per scenario too.
- **Break to run:** make `StreamedRun.residentChunks` (`S/SimulationCore/Session/StreamedRun.swift:151`) return `[]`. The render test must fail for every streamed id.

## Notes

- **Estimated saving:** about 400 s of baseline test time. About 172 s comes from the six deletions, about 150 s from the four end-only digests, about 55 s from the render test, and the rest from the small items.
- **Open goals searched:** `Goals/Todo`, `Planning`, `InProgress` and `Blocked`, for the twelve class names and the test names I propose to delete or change. The only hits are the ones cited. No verdict is "outdated".
- **Sibling classes:** `testTwoFreshRunnersEndEqual` and `testEveryCapturedFollowViewIsResident` also exist in `StreamedTerritoryAggroScenarioTests`, `StreamedCreatureEncounterTests` and `StreamedRangedCreatureShotTests` (packet scenarios-3). I did not judge those.
- **Dependency:** P1 and P2 rely on the fingerprint test and the 160x90 catalog render staying in the suite.

## Every test in batch scenarios-1

Added to the report so that each grouped row above names its tests.

- ScenarioCaptureTests, cheaper: testRenderStreamsCeilHalfDurationFramesAndKeepsTheFingerprint
- ScenarioCaptureTests, keep: testWatchdogFailsARenderWhoseFFmpegNeitherReadsNorExits, testCaptionShowsEachFramesHealthOnlyWhenOptedIn, testCLIReportsFFmpegFailuresAndExitsOne, testRenderWithFFmpegThatExitsBeforeReadingLeavesNoPNG, testRenderWithFFmpegThatDrainsInputThenFailsLeavesNoPNG, testRenderWithMissingFFmpegOverrideFailsBeforeAnyFile, testRenderWithFFmpegThatDrainsInputThenFailsCleanly, testRenderWithFFmpegThatExitsBeforeReadingFailsCleanly, testFrameIndexPastTheEndFailsAfterRenderAndKeepsTheMP4, testFramesLeaveTheStreamBytesAndFileSetUnchanged, testFramesWriteChosenFramesBesideTheMP4, testPNGWriteFailureAbortsTheRender, testWatchdogProbeListsOnlyNewDescendants, testFrameCountMatchesTheRenderedCount, testFramesRejectedOutsideRenderMode, testFillUnloadedChunksPaintsOnlyNonResidentChunks, testFramesListErrorsHaveTheirOwnCase, testOddAndSingleTickDurationsEndOnTheFinalFrame, testRenderDrawsEveryMaterialInView, testRenderAppliesLightingOverScenarioAmbient, testFFmpegLocatorPrecedenceAndInvalidOverrides, testFramesParseToSortedExpandedIndices, testUnknownScenarioFailsWithoutCreatingAFile, testCaptionFallsBackToScaleOneWhenTooWide, testLegacyArgumentsAreNotAScenarioCommand, testListParses, testMissingScenarioIdRejected, testOutValidated, testRenderParsesWithDefaultsAndExplicitSize, testScenarioWithRefRejected, testSizeAndUnknownArgumentsRejected, testUnknownArgumentListsFrames, testWatchdogStallRuleFiresOnlyWithoutProgress
- StreamedFallDeathTests, cheaper: testTwoFreshRunnersEndEqual
- StreamedFallDeathTests, keep: testCaptionShowsTheHealthBeforeAndAfterTheFall, testHeldMoveAndJumpDoNotMoveTheDeadCharacter, testFallKillsAtTheMeasuredTick
- StreamedFallDeathTests, covered: testEveryCapturedFollowViewIsResident
- StreamedFallThenHazardTests, cheaper: testTwoFreshRunnersEndEqual
- StreamedFallThenHazardTests, keep: testFallThenBiteAtTheMeasuredTicks, testTimeBoxIsTheBitePlusTheHold
- StreamedFallThenHazardTests, covered: testFingerprintIsRecorded
- StreamedBandBoundaryTests, covered: testTwoFreshRunnersEndEqual, testEveryCapturedFollowViewIsResident
- StreamedBandBoundaryTests, keep: testDescentCrossesTheSanctuaryAndShowsBothBiomesAtTheMeasuredTicks
- StreamedSanctuaryCrossingTests, covered: testTwoFreshRunnersEndEqual, testEveryCapturedFollowViewIsResident
- StreamedSanctuaryCrossingTests, keep: testCharacterRestsInTheSanctuaryAndLeavesAtTheMeasuredTicks

## Every test in batch scenarios-2

Added to the report so that each grouped row above names its tests.

- StreamedLavaBandTests, covered: testTwoFreshRunnersEndEqual, testEveryCapturedFollowViewIsResident
- StreamedLavaBandTests, cheaper: testSeedIsTheFirstWhoseWidestCameraShowsLavaUnhurt
- StreamedLavaBandTests, keep: testLavaComesIntoViewAtTheMeasuredTickAndStays
- StreamedBiomeTransitionTests, covered: testTwoFreshRunnersEndEqual, testEveryCapturedFollowViewIsResident
- StreamedBiomeTransitionTests, keep: testCharacterCrossesTheZoneWithBothBiomesInViewAtTheMeasuredTicks
- GuideCorridorDescentTests, covered: testTwoFreshRunnersEndEqual, testEveryCapturedFollowViewIsResident
- GuideCorridorDescentTests, keep: testStreamedCaptureCompositesDepthReadout, testDescentReachesDepth600AtTheMeasuredTick, testChunksInstallAfterTickZero, testCaptionBandHeightMatchesCaptionList
- ScenarioCaptureLightingTests, keep: testCatalogSweepReportsFrameLightSourceKinds, testStreamedLavaBandLitCellsUseTheBuilderLightsWithResidency, testScenarioFramesCarryTheRunsWitch, testExplosionFlashTickTenLightsOnlyWithinTheSpellLightReach, testCreaturePaletteLineupEmberwingBrightensCellsNearIt, testFrameLightMapForwardsResidency, testRenderFrameTurnsAnImpactedProjectileIntoASpellLight
- ScenarioCaptureLightingTests, cheaper: testLavaMeetsWaterLitCellsMatchTheFixturePathOnEveryFrame
- StreamedLitBackgroundTests, covered: testTwoFreshRunnersEndEqual, testEveryCapturedFollowViewIsResident
- StreamedLitBackgroundTests, keep: testBothBiomeBackgroundsAndTheSweepingLightAppearAtTheMeasuredTicks
- StreamedTerritoryPatrolScenarioTests, cheaper: testTwoFreshRunnersEndEqual
- StreamedTerritoryPatrolScenarioTests, keep: testMemberPatrolsFarFromTheCharacter
- StreamedTerritoryPatrolScenarioTests, covered: testEveryCapturedFollowViewIsResident
- StreamedGoldPickupTests, cheaper: testTwoFreshRunnersEndEqual
- StreamedGoldPickupTests, covered: testEveryCapturedFollowViewIsResident
- StreamedGoldPickupTests, keep: testKillDropsGoldTheCharacterWalksOverAndCollects
