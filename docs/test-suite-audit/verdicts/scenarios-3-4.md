## scenarios-3

Paths are relative to the repository root. No file of this packet is on the no-edit list, so every row is "now". The breaks are reasoned from source; none was run (read-only role, no builds).

| test or class | verdict | exact action | proof | when |
|---|---|---|---|---|
| ScenarioFingerprintTests (all 5, incl. `testCommittedFingerprintsMatchEveryCatalogScenario`, 11.5 s) | keep | none | Only test comparing all 58 catalog end states with committed values, so across processes and commits. AGENTS.md requires it. `endStateFingerprint` is called by shipping tool code (`Sources/CaptureComparison/FingerprintRecorder.swift:24`). ScenarioCaptureTests compares a render only with the same build's value, so it does not cover this. | now |
| SandboxRunnerTests/`testEveryCatalogScenarioReplaysIdentically` (11.3 s) | covered | Delete the test and its private `FinalState`/`finalState` helpers (`SandboxRunnerTests.swift:195-236`, used only by it). | Covering: ScenarioFingerprintTests/`testCommittedFingerprintsMatchEveryCatalogScenario` and ScenarioCaptureTests/`testRenderStreamsCeilHalfDurationFramesAndKeepsTheFingerprint` (three runs per scenario in one process, fingerprints compared). Break: fold a per-process value into a creature step in `CreatureTick` (a clock bit, or `Set<UInt64>` iteration order). The end `sessionDigest` then differs from the committed fingerprint of every cave scenario with creatures. The deleted test cannot see the `Set` variant at all (one hash seed per process). Its compared fields are fingerprint inputs: `sessionDigest` (folds creatures, `CreatureTick.swift:849`), position, health, outcome. Lost: character fields beyond position, and the "run changes the world" inequality, which the time-box tests prove by event. Same-process cave replay stays in AudioEngineFoundationTests/`testTwoFreshRunnersMatchDigestsEveryTickAndFingerprintAtTheEnd` and CreatureFactionBrawlTests/`testTwoRunsMatchSessionDigestAtCheckpointsAndAtTheEnd`. | now |
| SandboxRunnerTests (other 11) | keep | none | Runner contract (cast order, held move, paint ring, time box, cast failures); 0.2 s or less each. | now |
| StreamedSandboxRunnerTests/`testTwoFreshRunnersMatchFingerprintAndDigest` (5.5 s) | keep | none | The runner-level streamed replay test: per-tick snapshot digest, `installsAfterStart`, fingerprint, and `endStateFingerprint` equal to the runner's. It is what remains when the per-scenario copies go. | now |
| StreamedSandboxRunnerTests/`testOtherStreamedShowcasesEndAliveAtFullHealth` (5.0 s) | keep | none | Not covered. Of its nine scenarios, the grep showed an end-of-run full-health assertion in three classes at most (LitBackground, SanctuaryCrossing, LavaBand). The fingerprint holds health and outcome, but an intended re-record would hide a showcase that now ends hurt. New streamed scenarios are included automatically. | now |
| StreamedSandboxRunnerTests (other 10) | keep | none | Validation and rejection contract; 0.22 s or less each. | now |
| StreamedTerritoryAggroScenarioTests/`testTwoFreshRunnersEndEqual` (9.6 s) | covered | delete | See note 1. Fingerprint file `Tests/ScenarioFingerprints/streamed-territory-aggro.txt`; the time-box test also pins the exact gap at `chaseTick`. | now |
| StreamedCreatureEncounterTests/`testTwoFreshRunnersEndEqual` (8.4 s) | covered | delete | See note 1. `streamed-creature-encounter.txt`; the time-box test pins bite, hurt and death ticks and health per tick. | now |
| StreamedRangedCreatureShotTests/`testTwoFreshRunnersEndEqual` (7.6 s) | covered | delete | See note 1. `streamed-ranged-creature-shot.txt`; the time-box test pins the shot and hit. | now |
| StreamedTerritoryAggroScenarioTests (other 2), StreamedCreatureEncounterTests (other 2), StreamedRangedCreatureShotTests (other 3) | keep | none | The mandated time-box tests plus the follow-view checks (about 0.2 s each). `testEveryCapturedFollowViewIsResident` also checks the default video size, which the 129 s capture sweep does not. `Goals/Todo/world-streaming-creatures/streamed-creature-shot-damage-tests.md:25` relies on the ranged class existing. | now |
| WitchCaptureTests (all 5) | keep | none | Each entry point (cave scenario, streamed scenario, cave `--ref`, beacon `--ref`, exit dashes) has one test and none repeats another. The Beacon test is not outdated: `BeaconRun` and `BeaconCapture` still ship (`Sources/CaptureComparison/main.swift`, `README.md:546-566`). The removal goal the packet cites (`Todo/beacon-run-removal.md`) is not in this worktree's Goals; that goal deletes the test with the code. | now |
| CaptureComparisonRefModeTests/`testOutIsRejectedWithUsageAndWritesNothing` (2.0 s) | cheaper | Loop over `["x.mp4"]` only: one launch in place of two, about 1 s. | `ScenarioCommand.parse` returns nil without `--scenario`. `parseArgs` (`main.swift:49`) then throws `unknownOption("--out")` at the option, before reading its value, so the file name cannot change the path. | now |
| CaptureComparisonRefModeTests (other 2) | keep | none | `--ref` is live: README, `docs/interfaces/beacon-run.md:49`, and the merge report per `Goals/Planning/capture-comparison-ref-retire.md` (waiting on an owner decision). The parser is top-level code in `main.swift`, so there is no in-process substitute. Each launch hits a different branch. | now |

Notes:

1. **Proof for the three streamed deletions.** Covering tests:
   - ScenarioFingerprintTests/`testCommittedFingerprintsMatchEveryCatalogScenario`: the streamed fingerprint folds snapshot digest, position, tick, health, outcome and the creature digest.
   - SimulationCoreTests StreamedRunReplayTests/`testEveryBandReplaysWithItsCreatures`: two same-process runs per band with live creatures, comparing `stateDigest` and `creatures`.
   - StreamedSandboxRunnerTests/`testTwoFreshRunnersMatchFingerprintAndDigest`.

   Break: in the `StreamedCreatures` step, order updates by `Set` iteration or fold a clock bit into a chase or shot step. The committed fingerprint of that scenario mismatches and the band replay diverges.

   Lost: the tick of first divergence, and equality of debris and `usedSanctuaries`, which `stateDigest` holds and the streamed fingerprint omits.

   Cost reading (inferred from the timings, not profiled): the same scenario runs once to the end in 0.2 s in `testEveryCapturedFollowViewIsResident`, so the 8 to 10 s is the two whole-world digests per tick.

2. **Cross-packet condition.** These deletions assume the following stay:
   - ScenarioFingerprintTests' committed test;
   - StreamedRunReplayTests/`testEveryBandReplaysWithItsCreatures`;
   - the fingerprint comparison inside ScenarioCaptureTests (scenarios-1).

   If the scenarios-1 verdict drops that comparison, keep `testEveryCatalogScenarioReplaysIdentically` instead: it is the cheaper same-process sweep (11 s against 129 s).

3. **Same body elsewhere.** `testTwoFreshRunnersEndEqual` has the identical body in the other streamed scenario classes of scenarios-1 and scenarios-2; the same proof applies there.

4. **Seed rule.** Fixed world seeds without stored output remain in `StreamedSandboxFixture` (seed 1) and WitchCaptureTests (seed 42, twice). No assertion needs those worlds. `DailyWorld` does not exist in this worktree; it arrives with boss-arena-daily-seeds, so switching them is "later".

5. **Fingerprints may move.** That session also edits the streamed and cave world generators, so committed fingerprints may need re-recording when it lands. No test change follows from that.

Saving: about 38 s of the packet's 75.6 s.

## scenarios-4

No file of this packet is on the no-edit list either.

| test or class | verdict | exact action | proof | when |
|---|---|---|---|---|
| SandboxShowcaseTests (all 39, 6.1 s total) | keep | none | These are the time-box tests AGENTS.md requires per showcase scenario; the slowest is 1.1 s. `Goals/Todo/scenario-list-merges-cleanly.md:55` plans around the file. The two PNG writers run only under `NOIRPX_LIGHT_TINT_PNG` and `NOIRPX_WATER_GLINT_PNG_DIR`, so they cost nothing in the gate. | now |
| WandLightDarkCaveTests/`testSheRunsTurnsAndStopsAtTheTicksTheRationaleNames` (1.2 s), `testTheGlowSlidesAlongTheCeilingWithTheTip` (1.2 s), `testTheTipChangesSideAtTheTurn` (1.5 s) | cheaper | Make `play()` static and cache it: `private static let played = Result { try play() }`; each test reads `try Self.played.get()`. Assertions unchanged. | Each test replays the whole 110-tick scenario with two light maps per tick, and the three replays are identical. All are under the 3 s own-process threshold, so they share a process and the fixture is built once: about 2.4 s saved. If the runner ever isolates them, the change is neutral. The asserts inside `play()` then report in whichever test reads it first. | now |
| WandLightDarkCaveTests/`testOnlyThisScenarioIsRenderedWithTheGamesAmbient` (2.1 s) | cheaper | Stop each render after frame 20: in the sink, after `frames.append($0)`, throw a private `Enough` error once `frames.count > frame`, and catch it around `ScenarioRender.render`. Assertions unchanged. | Only frame 20 is compared, but both scenarios are rendered whole (118 and 110 ticks, 59 and 55 frames at 320x180). `render` calls `try sink(pixels)`, so the throw propagates; 21 frames are then rendered instead of 59 and 55. The catalog-wide `ambientLevel(of:)` loop and both comparisons per scenario stay. Roughly 1 s saved (estimate, not measured). | now |

Notes:

- **Optional cleanup, no time gained.** The two environment-gated PNG branches and their `print` lines in `SandboxShowcaseTests.swift` (around lines 1075-1081 and 1242-1263) have no reader in `Goals`, `docs`, `scripts`, `README.md`, `PLAN.md`, `INTERFACES.md` or `Sources`. Deleting them loses only a manual evidence picture.
- **Catalog seeds.** Every scenario here is a catalog scenario with a committed fingerprint, so their seeds fall under the stored-output exception; whether 58 recorded scenario seeds fit the "at most five" limit is a question for the owner's rule, not for these tests.

Saving: about 3.5 s of the packet's 12.1 s.

## Every test in batch scenarios-3

Added to the report so that each grouped row above names its tests.

- ScenarioFingerprintTests, keep: testCommittedFingerprintsMatchEveryCatalogScenario, testRecorderWritesStaleRemovesAndSparesOtherFiles, testFingerprintFollowsStateTheMaterialDigestLeavesOut, testNoFingerprintOutlivesItsScenario, testRecordCommandParsesExactlyOneDirectory
- SandboxRunnerTests, covered: testEveryCatalogScenarioReplaysIdentically
- SandboxRunnerTests, keep: testCastWandFiresTheLoadoutInSlotOrderWithPayload, testMoveIsHeldUntilTheNextMove, testPaintCannotOpenTheBorderRing, testCastSpawnsProjectileAndZeroDistanceCastFails, testDurationOneRunsOneTick, testCastWandThatCannotStartThrows, testInitLoadsSpellsAndCreaturesInDeclarationOrder, testInitSelectsLayoutPerksAndGivesTheWandTheirValues, testInitStampsShapesInOrderInsideAWallRing, testPaintAppliesOnTheNextMaterialTick, testStepRunsExactlyTheTimeBoxThenRefuses
- StreamedSandboxRunnerTests, keep: testTwoFreshRunnersMatchFingerprintAndDigest, testOtherStreamedShowcasesEndAliveAtFullHealth, testStepPastTimeBoxThrowsAlreadyFinished, testCaveInitKeepsFieldsInCave, testStreamedCastSpawnsAPlayerProjectile, testStreamedCastValidatesAimAndSpell, testStreamedRejectsPaintAndCastWand, testCaveRunnerRejectsStreamedScenario, testStreamedRejectsCameraOutsideRange, testStreamedRejectsInvalidStart, testStreamedRejectsMoveOutsideRangeAndInputOutsideTimeBox, testStreamedRunnerRejectsCaveScenario
- StreamedTerritoryAggroScenarioTests, covered: testTwoFreshRunnersEndEqual
- StreamedTerritoryAggroScenarioTests, keep: testEveryCapturedFollowViewIsResident, testMemberChasesTheCharacterFromBeyondDetection
- StreamedCreatureEncounterTests, covered: testTwoFreshRunnersEndEqual
- StreamedCreatureEncounterTests, keep: testCharacterMeetsBitesAndKillsTheScuttler, testEveryCapturedFollowViewIsResident
- StreamedRangedCreatureShotTests, covered: testTwoFreshRunnersEndEqual
- StreamedRangedCreatureShotTests, keep: testEveryCapturedFollowViewIsResident, testCharacterAndShooterAreInViewFromTheFirstShotToTheHit, testGeneratedRangedCreatureShotHitsTheCharacterWithinTheTimeBox
- WitchCaptureTests, keep: testStreamedFramesDrawHerInTheRunsPose, testCaveFramesDrawHerInTheRunsPoseWithHazardMarksOnTop, testCaveReferenceFramesDrawHerInTheRunsPoseOverTheUpscaledCells, testBeaconReferenceFramesDrawHerIdleOverTheUpscaledCells, testExitDashesAreInFrontOfHer
- CaptureComparisonRefModeTests, keep: testUnknownOptionOrMissingValueExitsOneWithUsage, testRefDoesNotCheckOutAndKeepsTheStream
- CaptureComparisonRefModeTests, cheaper: testOutIsRejectedWithUsageAndWritesNothing

## Every test in batch scenarios-4

Added to the report so that each grouped row above names its tests.

- SandboxShowcaseTests, keep: testLavaMeetsWaterBoilsFarMoreWaterThanItTurnsToStone, testLevelExitBandShowcaseDrawsMarkerThroughScenarioRender, testPlayerHazardStatusesOutlastContact, testMaterialTerrainTiersInteractionsWithinTimeBox, testBombCraterDigsSandAndRockWithinTimeBox, testBrakedFallClimbsAtFullSpeedThenBrakesTheDropAndLandsUnharmed, testLiquidImpactSplashPlaysEachLanding, testWaterGlintLightsSurfaceAtGrazingAngles, testLavaPoursThroughTheBurningFireColumn, testFireboltsIgniteTheOilPool, testPlayerStatusEffectsShowsBurningThenWetThenStun, testPayloadSpeedUpThrowsTheSecondBombFarther, testLightThroughLiquidsTintsSubmergedSand, testCreatureUnderpassChaseReachesPlayer, testCreaturePaletteLineupKeepsAllSixSpeciesAliveBesideLava, testCorpseSettlesBurnsToAshAndLootIsCollected, testGlassCannonShardKillsTheCrawlerWhoseBiteDoesNoHarm, testBombCraterDebrisLandsInWater, testWandPartFlagsInteractionFinishesInsideTheTimeBox, testCreaturesChaseHaltAtTheTrenchesAndBurn, testLiquidCurrentCarryMovesTheAirbornePlayerDownstream, testExplosionBlastShapeCratersRoundAndShadowsBehindWallWithinTimeBox, testNestedPayloadChainReleasesBothHopsInsideTimeBox, testWandPartFlagsCastsBothGroupsFreeStraightAndChained, testWandPartFlagsWithoutNoSpreadScattersTheSpells, testHazardDamageTicksLowersHealthEveryTick, testDrawManyVolleyFiresTwoSpellsTogetherAndThirdOneStepLater, testWandPartFlagsWithoutChainCastFiresOneSpellPerStep, testWandPartDropsAndIsCollectedInsideTimeBox, testHexmageVolleyHitsThePlayer, testEmissiveSelfLightKeepsLoneEmittersReadable, testWandPartFlagsWithoutAlwaysCastFiresNoFirebolts, testTimerBoltReleasesItsBombSixtyTicksIntoFlight, testLevelTransitionShowcaseErasesFallsAndLatchesInTheBand, testTurretmothBoltLowersPlayerHealthOnce, testExplosionFlashBurstFadesWithinTimeBox, testJumpBufferLandingJumpsOnFirstGroundedTick, testWandPartFlagsWithoutManaFreeCannotStartTheCast, testCreatureSpeciesGalleryKeepsEverySpeciesAliveInItsOwnChamberAndInFrame
- WandLightDarkCaveTests, cheaper: testOnlyThisScenarioIsRenderedWithTheGamesAmbient, testTheTipChangesSideAtTheTurn, testTheGlowSlidesAlongTheCeilingWithTheTip, testSheRunsTurnsAndStopsAtTheTicksTheRationaleNames
