## Packet hosted-run-1

Nothing was run or edited. Savings are estimates from the packet's baseline times, and the two code breaks are reasoned from source, not executed.

File for the first five rows: `AppleHostTests/LevelCompleteTransitionTests.swift` (on the no-edit list). The other session's pending diff there only swaps `seed = 1` (L16) and `startTitleRun(seed: 42)` (L833) for `DailyWorld.seed`.

| test or class | verdict | exact action | proof | when |
|---|---|---|---|---|
| `testDigToExitFromEveryHeightAboveTheBand` (115.7 s) | cheaper | L880: heights `[1, 4, 5, 40]`, stalls unchanged. 12 of 27 cells, about 51 s. | `Goals/Merged/0.336.0.headless-dig-to-exit-timing-independent.md:104` says the worker clear is height-independent and to trim to boundary heights on budget. Its RED record (:95) shows heights 1-5 passed on the old code and 8-40 failed at stalls 40 and 200, so 40 keeps the old failure reachable. 1 is the first-tick latch; 4 and 5 straddle `exitShaftRowsPerTick = 4` (`AppleHost/SimulationWorker.swift:149`). Each cell costs a fresh model plus `stand` (L851-876). | later |
| `testDigToExitReachesTheSanctuaryWhateverTickItDigsOn` (35.6 s) | cheaper | L829: `digTick` in `[0, 70, 200]`, stalls unchanged. 9 of 15 cells, about 21 s. Also fix the cell label "seed 42" (L831) once the seed is the day's. | The RED record (:95) was the same at every dig tick; only the stall decided the outcome. Ticks 40, 70, 80 sampled seed 42's ice pour and have no recorded reason; the day's seed has no such tuning. Start, early and settled remain. This test alone covers a stall shorter than the fall from spawn (stall 40). | later |
| `testExitShaftEndsWithItsRunGeneration` (8.9 s) | keep | none | Only test of a restart before the request, a restart mid-fall and a stale generation, compared by `sessionDigest`. Planned use in `Goals/Todo/starting-run-cache-hosted.md:63`. | later |
| `testDigToExitLeavesNoPaintForLevelTwo` (1.7 s) | duplicate | Delete L732-737. | Covered by the "arrival" section of `testExitShaftEndsWithItsRunGeneration` (L961-969): the same four statements, then more. Break: drop `run.exitBoundaryRow != nil` from the guard at `SimulationWorker.swift:1245`; the covering test should fail at L808 ("the exit shaft job outlived the level"). Re-check that the arrival section survives the other session's landing. | later |
| Other 19 tests (0.02 to 1.9 s each) | keep | none | Each pins a distinct behaviour. They include the save/resume tests `testSaveInSanctuaryWritesSlotWithNextLevel`, `testSaveAndQuitInSanctuaryLoadsBackAndExits` and `testLevelTransitionsKeepRunIdentity`, and the negative tests `testGoldGrantHasNoPlayerPath` and `testExitShaftClearHasNoPlayerPath`. | later |
| `HeadlessStateRouteTests.testRouteGroup0` to `testRouteGroup9` (140.3 s) | keep | One addition from packet 2: in `runRoute` (L122-128), after a line equal to `dig-to-exit` replies ok, assert `reply.fields["elapsedMs"] is Int`, `host.model.sanctuaryState` is `.inSanctuary`, and bundle `health == maxHealth`. | Only test that runs the 30 scripts `scripts/noirpx-headless goto` uses (`docs/game-states.md:45`); four open Todo goals add routes. About 76 s is real-time pacing written into the routes. The test asserts state after those settles (full health L146-150, creatures L164, health bounds L166-178), so skipping waits would weaken it. | now |
| `testStreamedRoutesTypeTheirSeed`, `testRunSummaryNamesTheSeedOrSaysNoRun`, `testRoutesLeaveUntilOnTheSharedLimit`, `testEveryAppScreenHasARoute`, `testRouteGroupsStayBounded` (0.1 s together) | keep | none | Static guards on the route files. `testRouteGroupsStayBounded` protects the per-case allowance of `Goals/Merged/0.438.1.headless-route-test-case-allowance.md`. | now |

File for the last two rows: `AppleHostTests/HeadlessStateRouteTests.swift` (not on the list).

Notes:
- **Pacing breakdown:** the 76 s is 22 `wait 1500`, 4 `wait 2500`, 4 `wait 500`, two 1500 ms drags, about 760 frames at 60 fps (`AppleHost/Headless/HeadlessHost.swift:139`), and a 30-frame title settle per route.
- **Not taken:** `streamed-map.script` repeats `streamed-map-local.script` line for line plus one click, about 9 s. Sharing one host would stop running `streamed-map` from the title as `goto` does.
- **Seed rule:** the routes type seven recorded seeds (42, 1, 7, 2, 28, 351, 6275742153477980177), two over five if routes count as stored-output tests. The reason given for seed 1 in `scripts/headless-states/sanctuary.script` looks stale since 6bc7e01fa, because four other routes dig on seed 42. Changing route seeds changes documented pictures, so it is outside these test edits.
- **Scale:** the dig tests guard a headless-only command, and after both trims still cost about 80 s.

## Packet hosted-run-2

File: `AppleHostTests/HeadlessHostTests.swift` (not on the no-edit list; methods can go, the file cannot).

| test or class | verdict | exact action | proof | when |
|---|---|---|---|---|
| `testMoveDrivesBrushPointer` (3.1 s), `testPaintHoldFeedsCenter` (3.2 s), `testPauseAndExitHideOutline` (3.4 s), `testLoadingTransitionHidesOutline` (3.9 s) | cheaper | In each (L705, L758, L780, L808) replace `try await startCaveRun()` with `try await startRun()` then `await host.step(frames: 2)`. Delete `startCaveRun` (L659-669). About 6 s saved. | `startCaveRun` replays `cave-run.script`, whose lines equal `startRun` (L537-545) plus `wait 1500`. No assertion needs the settle: `testHUDPressStillTracksPointer` asserts the outline straight after `startRun`, and `testLoadingTransitionHidesOutline` asserts it two frames after `until loaded` following its restart. | now |
| `testDigToExitBlocksUntilTheSanctuary` (4.4 s) | cheaper | Move its three assertions into `HeadlessStateRouteTests.runRoute` (row 6 of packet 1), then delete L504-515. | Five routes already run `dig-to-exit` through the same session code (seed 42 four times, seed 1 once) in `testRouteGroup1` to `testRouteGroup5`. With the assertions on that line they check everything this test does, on five runs instead of one. Break: make `HeadlessSession.digToExit` (`AppleHost/Headless/HeadlessSession.swift:338-374`) return before `.arrived`; those five groups should fail. The deterministic no-damage proof stays in `LevelCompleteTransitionTests`. | now |
| `testPointerCellRecomputedAsCameraMoves` (2.4 s) | cheaper | Drop `"wait 1500"` from the line list at L733-734. About 1.5 s saved. Run it several times to confirm. | Commit 6f7a88f70 made the test wait for the camera to move sideways, under `hostTestHangLimit`, and its comment already allows an unsettled camera. The assertions compare samples and do not need a settled start. | now |
| Other 22 tests (0.01 to 2.3 s each): `testDigToExitWatchVerdicts`, `testStateReportsWorkerTimingPercentilesOfARun`, the three footprint and title-timing `state` tests, seven slider and settings tests, three right-press tests, `testHUDPressStillTracksPointer`, two hit-test round trips, two title render tests, `testSynthesizedClickAndEscapeChangeModelState`, `testCaptureRecordsItsFrameAndNeverOverwrites`, `testHeadlessAudioNeverStartsTheOutputEngine` | keep | none | Each asserts a distinct host behaviour through the real view, renderer or session. Their floor is the 0.5 s title settle plus about 1 s where a run loads. | now |

Notes:
- **Keeps not fully cross-checked:** I judged the 22 keeps from this class's source and did not search other targets for an overlapping unit test of each.
- **Seed rule:** `startRun` types seed 42 (L539-540) and `testPointerCellRecomputedAsCameraMoves` types seed 2 (L733). Neither is a stored-output test, so under the owner's rule both should type the day's seed. I did not check whether `openPickerOnARun`'s empty world point (L560) or the gallery walk holds on arbitrary seeds, so this is a follow-up, not a verdict.
- **Not taken:** sharing one title host across the 13 title-only tests would save about 6 s but would let settings and volume leak between tests.

## Every test in batch hosted-run-1

Added to the report so that each grouped row above names its tests.

- LevelCompleteTransitionTests, cheaper: testDigToExitFromEveryHeightAboveTheBand, testDigToExitReachesTheSanctuaryWhateverTickItDigsOn
- LevelCompleteTransitionTests, keep: testExitShaftEndsWithItsRunGeneration, testTriggerRearmsForLevelTwoLatch, testNewRunAfterLatchRearms, testCompletionSendsOneNextLevelThenSanctuaryThenLevelTwo, testLevelTransitionsKeepRunIdentity, testPlayTimeNeverDropsThroughSanctuaryAndLevelTwo, testTwoContinueTapsEnterLevelTwoOnce, testSaveAndQuitInSanctuaryLoadsBackAndExits, testBuySpellAndWandShowInEditAndCarryToLevelTwo, testNoSanctuaryStartsLevelTwoDirectly, testExitReadoutFallsAndHidesInSanctuary, testSaveInSanctuaryWritesSlotWithNextLevel, testDigToExitRefusesTitlePausedAndSanctuary, testPausedLatchSendsNothingUntilResume, testIndexedBuyTagBuysEachKind, testOutOfRangeBuyTagIgnored, testGoldGrantHasNoPlayerPath, testPanelKeysActOnlyWhilePanelShown, testExitShaftClearHasNoPlayerPath, testRenderFrameCarriesExitBoundaryRowOnFullAndIncrementalPaths
- LevelCompleteTransitionTests, duplicate: testDigToExitLeavesNoPaintForLevelTwo
- HeadlessStateRouteTests, keep: testRouteGroup5, testRouteGroup2, testRouteGroup1, testRouteGroup3, testRouteGroup6, testRouteGroup4, testRouteGroup8, testRouteGroup0, testRouteGroup7, testRouteGroup9, testStreamedRoutesTypeTheirSeed, testRunSummaryNamesTheSeedOrSaysNoRun, testRoutesLeaveUntilOnTheSharedLimit, testEveryAppScreenHasARoute, testRouteGroupsStayBounded

## Every test in batch hosted-run-2

Added to the report so that each grouped row above names its tests.

- HeadlessHostTests, covered: testDigToExitBlocksUntilTheSanctuary
- HeadlessHostTests, cheaper: testLoadingTransitionHidesOutline, testPauseAndExitHideOutline, testPaintHoldFeedsCenter, testMoveDrivesBrushPointer, testPointerCellRecomputedAsCameraMoves
- HeadlessHostTests, keep: testStateReportsWorkerTimingPercentilesOfARun, testASliderDragFromThePauseMenuSettingsNeverPaints, testARightPressBelongsToWhereItBeganWhereverItIsReleased, testARightDragOnAPauseMenuSettingsSliderChangesNoVolumeAndNeverCasts, testARightClickOnAHudControlDuringARunNeverCastsButOnTheWorldItDoes, testHUDPressStillTracksPointer, testSlidersStayClickableByNameAtAnyVolume, testChangingSettingsWritesNothingToUserDefaults, testDraggingTheSfxAndMusicSlidersDrivesOnlyThatSlider, testTitleSnapshotIsNonBlankAndUnchangedAcrossSkippedFrames, testAudioTabRectsRoundTripThroughHitTestAwayFromHalfVolume, testClickingASliderSetsItsVolumeFromThePosition, testSynthesizedClickAndEscapeChangeModelState, testASliderDragDrivesOnlyThatSliderWhereverItGoes, testCaptureRecordsItsFrameAndNeverOverwrites, testUIRectsRoundTripThroughHitTest, testDrawableAndOffscreenRendersOfTheTitleAreByteEqual, testStateFailsWhenTheFootprintCannotBeRead, testStateReportsEmptyWorkerTimingWindowsOnTheTitle, testStateReportsPositiveCurrentAndPeakFootprint, testHeadlessAudioNeverStartsTheOutputEngine, testDigToExitWatchVerdicts
