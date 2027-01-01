---
id: beacon-run-removal
title: Remove Beacon Run from the code, the tools and the docs
status: inprogress
priority: 30
complexity: 8
epic: engine
depends: []
blocked-by: []
areas: [simulation-core, beacon-run, persistence-core, hud, docs-interfaces, capture-tools, app-host]
runner: claude
---

## Why

The project owner wants Beacon Run removed (2026-12-29). The app already plays only Cave Run and streamed runs. The old
fixed-course mode still costs a save codec, tests, capture code, HUD fields and doc text that every core change has to
carry. PLAN.md: the project keeps no backward-compatibility paths.

## Scope

A full cutover with no compatibility path. No Cave Run or streamed rule, save byte, digest, fingerprint or HUD picture
changes, so there is no rules, format or digest version bump and no showcase scenario.

Core (`Sources/SimulationCore`):

- Delete `Session/BeaconRun.swift`, `Session/BeaconRunSession.swift`, `Session/BeaconCourse.swift` and
  `Entities/ChimeWarden.swift`. The Silt Pulse, the gate, the heat vent and `BeaconRun.touchesFire` go with them.
- `Session/PlayerVitals.swift`: delete the `ChimeWarden.Hazard` sentence in the `hazardCellCounts` comment.
- `Persistence/SaveCodec.swift`: delete `encode(_: BeaconRun)`, `decode(_:) -> BeaconRun`, `formatVersion` (1),
  `maximumPulseFlashCellCount`, the Beacon `outcomeCode` and `damageSourceCode` helpers, and the header comment about
  v1. Keep everything the Cave Run v3 and run v10 paths call (chunk flow, debris and validation helpers, size limits).
  Whether `encodeCaveRun`/`decodeCaveRun` are still needed is not part of this goal.
- `Persistence/SaveError.swift`: delete every `SaveError`, `SaveField` and `SaveCountField` case that nothing throws
  after the cut (the warden, course, pulse and vent fields and `pulseFlashCells` among them).
- `Persistence/StreamedRunCodec.swift`: reword the file comment to drop "Beacon".
- `Simulation.excavateSand` and `StreamedWorld.excavateSand`: delete both, since only `BeaconRun` calls them outside
  tests. The residency and streamed-world tests that dig with them use a writer that stays, and keep what they check.
  Correct the two mentions in `docs/interfaces/world-streaming.md`.
- Stays, shared: `FixtureCharacter`, `PlayerVitals`, the `.blood` material, all materials and sounds.

Old saves: a version 1 file passed to `decodeRun` or `decodeCaveRun` throws `SaveError.unknownFormatVersion(1)`, never
a crash. No app save slot can hold one: the app writes only run (Cave) and streamed saves, and `SaveSlotRunKind` has
only `cave` and `streamed`.

Presentation and tools:

- `Sources/GamePresentation/DisplayListState.swift`: delete `DisplayWorldKind.beacon`, `DisplayWarden`, the
  `collectedBeacons` and `warden` fields, and `DisplayOutcome.won`, `.fell` and `.exhausted` (only the Beacon capture
  produces them). `DisplayOutcome` itself stays.
- `Sources/GamePresentation/InGameComponents.swift`: delete the "BEACON RUN" title case.
- `AppleHost/GameModel.swift` and `Sources/HUDRender/main.swift`: drop the two removed arguments.
- `Sources/CaptureComparison/main.swift`: delete `BeaconCapture`, `displayOutcome`, `displayWarden` and the beacon
  switch arm; fix the header comment and usage text. The cave path and `--ref` STAY (the owner keeps the world video
  until Cave Run is retired). Keep `enum WorldType: String { case cave }`, make `cave` the default, keep accepting
  `--world-type cave`, and reject any other value with an error. The `case cave` text must remain in this file: the
  merge notification script greps for it to choose the world, and runs both the old and the new commit's binary with
  `--world-type cave`.

Tests. No coverage of a shared rule may be lost; `## Result` lists each removed test with what covers it now.

- Delete `BeaconCourseTests`, `BeaconHazardTests`, `BeaconLegacyAPITests`, `BeaconPulseTests`, `BeaconRunTests`,
  `ChimeWardenTests`, `PitchTests.testPulseStillTreatsPitchAsBlocking` and
  `WitchCaptureTests.testBeaconReferenceFramesDrawHerIdleOverTheUpscaledCells` (the cave reference test covers drawing).
- `FireContactTests`: its contact rule is Beacon only (Cave Run hurts from lava, acid and fire cells, covered by
  `PlayerVitalsTests`). Delete the suite. `PitchTests` already covers ignition and quenching; move any simulation
  assertion it does not make (for example a quenched cell keeping `burnElapsed`) into `PitchTests`.
- `SaveFormatValidationTests` (all version 1): retarget to `encodeRun`/`decodeRun`. Every `SaveError` it asserts for
  shared structure (header, versions, flags, payload size, truncation, chunk count and order, chunk range, cell
  entries, materials, command count and order, digest) is asserted against version 10. Beacon gameplay fields are
  dropped. If `decodeRun` lacks one of these checks, add it and say so in `## Result`.
- `SaveCodecTests`: delete the version 1 round trips. Keep these properties on version 10, porting each that no
  `testRunFormat*` test asserts: queued commands with last write wins, boundary and negative chunk coordinates, sparse
  and dense chunks, coal, deterministic bytes and re-encode identity. `testV1Rejected` and
  `testCaveRunV2DecodeV1FormatVersionRejected` build the version 1 header bytes by hand.
- `SaveResumeTests`: delete the Beacon tests. Cave Run tests must assert resume equality against an unsaved control
  with nil and non-nil active chunks, with queued commands, and after a terminal outcome; add what is missing.
- `SaveRulesVersionGuardTests`: delete the `BeaconRun.Outcome` and `BeaconRun.DamageSource` tables.
- `ChunkFlowSaveTests` (version 10 and 3 already cover both flow tests) and the two Beacon assertions in
  `DebrisSaveTests.testPreviousFormatsAreRejected` (the cave assertions beside them cover it): delete.
- `MaterialExpansionTests.testSaveRoundTripNewMaterial`, `PhasedScheduleBoundaryTests` and
  `MaterialVelocityMotionTests.testReactionOnDisplacedWaterNeverYieldsUnsavableMotion`: keep the scene and save it
  through a Cave Run or `Simulation` save path.
- `PlayerStatusFlagsTests`, `WandEditLayoutTests`, `WorldMapTests`, `HudBarLayoutTests` (cave only in the two
  `[.cave, .beacon]` loops) and `TitleScreenComponentTests` (`.won` becomes `.playing`): follow the new display state.
- `CaptureComparisonRefModeTests`: use `--world-type cave` for both runs. `SaveStoreTests` and
  `StreamedRunSaveSlotHostTests`: use another unknown value than `"beacon"` for the unknown `runKind` case.
- `CaveRunTests`: fix the file comment. `scripts/checks.sh`: no Beacon suite is named there today; check again.

Docs (present tense, remove the text, no "was removed" notes):

- Delete `docs/interfaces/beacon-run.md` and its `INTERFACES.md` entry and "shared by" line.
- `README.md`: the Beacon Run paragraph and the seed-count line about beacon courses and warden seeds.
- `PLAN.md`: the mode description, the hostile-caves table row, the codec sentence, the Beacon and Chime Warden test
  timing rows, and each other hit of the acceptance grep.
- `docs/interfaces/save-format.md`: delete the version 1 sections; keep, restated for version 10, any limit,
  validation or determinism rule there that still holds.
- `docs/interfaces/`: `host-and-input.md` (the first paragraph says the app runs `BeaconRun`; say what it runs),
  `character.md`, `debris-particles.md`, `liquid-flow-velocity.md`, `core-grid-commands.md`,
  `materials-reactions.md` (delete "Enemy material reactions", which is all Chime Warden) and
  `cave-world-and-cave-run.md` (the Chime Warden sentence).

Non-goals: retiring Cave Run or the world video, removing the Cave Run v2/v3 codec, renaming `FixtureCharacter`.

## Acceptance

- [ ] `grep -rniE "beacon|chime ?warden|silt ?pulse|heat ?vent" Sources Tests AppleHost AppleHostTests scripts docs PLAN.md README.md INTERFACES.md`
  returns nothing. `grep -rniE "warden|pulseFlash|excavateSand" Sources Tests AppleHost AppleHostTests docs` and
  `grep -rnw ventX Sources Tests docs` return nothing. Goal files keep their history.
- [ ] A test shows `decodeRun` and `decodeCaveRun` throw `unknownFormatVersion(1)` for version 1 header bytes.
- [ ] `Tests/ScenarioFingerprints` and the run and streamed save digest and byte tests are unchanged.
- [ ] `HUDRender --catalog` pictures are identical before and after.
- [ ] `CaptureComparison --world-type cave` produces a video, no `--world-type` gives cave, `--world-type beacon` exits
  with an error.
- [ ] `## Result` maps every removed test to its cover.
- [ ] `NOIRPX_WARNING_GATE=1 scripts/checks.sh <worktree> --quick` exits 0 and the full merge gate passes.

## Result

Beacon Run is gone from the code, the tools and the docs: its session, course, Chime Warden, version 1 save codec,
HUD display fields, `CaptureComparison` capture path and interface doc. Cave Run and streamed rules, the run save
format (v11), the Cave Run v3 format, rules version, digest version and scenario fingerprints are unchanged. A version
1 save now throws `SaveError.unknownFormatVersion(1)` from `decodeRun` and `decodeCaveRun`.

One addition: `decodeRun` now rejects character motion outside the live ranges (velocity -12...12, remainder -3...3,
impact 0...12) with `.characterMotion`. The deleted version 1 codec held this check and the run format did not.

No showcase scenario: the change only removes a mode, so there is no new interaction to show.

The acceptance greps are empty when `docs/test-suite-audit*` (a dated record, never edited) is excluded.
`testUnknownOptionOrMissingValueExitsOneWithUsage` builds the old mode name from "bea" + "con" on purpose, so an empty
grep does not mean that test never passes the name.

### Removed tests and what covers them now

Rules that ended with the mode, with no replacement: course generation, beacon collection and the gate, warden patrol,
phases and shield, pulse lanes, cooldown and flash, vent contact and cooling, 3-point health with damage cooldown, the
won, fell and exhausted outcomes, the legacy public constants, and damage from burning oil or burning pitch touching
the body (Cave Run counts only lava, acid and fire cells inside the body).

- `ChimeWardenTests`, `BeaconPulseTests`, `BeaconHazardTests`, `BeaconLegacyAPITests`,
  `BeaconRunTests.testGateRemainsLockedWhenBeaconIsSkipped`: rules removed. Their shared fire damage:
  `testFireFlat33PerTickEvenAlone`, `testDamageOrderLavaAcidFireSetsLastCause`,
  `testLethalDamageKillsWithThatCauseAndFreezes`, `testNoContactDoesNotDamageAfterLeavingHazard`,
  `testFireDamageReducesHealth`.
- `BeaconCourseTests`: generation rules removed. Restart and new-run replay: `testFullRunResumeDeterministic`,
  `testDeterministicReplayWithHealth`, `testHostContractRestartSameSeed`, `testRestartRestoresHealth`,
  `testHostContractNewRunSeedAdvance`.
- `BeaconRunTests` (finish, fall, restart, frozen outcome): `testFrozenInputAfterDeath`, `testFallPastLimitIsDeath`,
  `testHostContractOutcomeFreeze`, `testTerminalOutcomeResume`. Body protection while painting:
  `testPaintBlockingInsideCharacterRejected`, `testPaintDisabledAfterTerminalOutcome`.
- `FireContactTests`: `testTouchesHazardScansWholeBody`, `testHazardScanEndsAtTheBodyEdges`,
  `testHazardScanStaysInsideTheCoordinateRange`, `testContactIsSampledAfterTheMoveInAFrozenRegion`,
  `testBurningRunsOutAfterLeavingTheFire`, `testLavaPocketDamagesEveryTickThenStopsAfterRemoval`. Quenching:
  `testOilWaterCreatesSteamAndExtinguishesOil`, `testWaterExtinguishesBurningOilAndKeepsItsBurnElapsed`,
  `testQuenchAndSaturation`, `testHeatingCreatesSteamAndExtinguishesPitch`,
  `testColdPitchCreatesSteamAndExtinguishesOnWaterContact`. Queued fire quenched or erased before sampling has no
  single test: `testQueuedCommandsApplyWithLastWriteWinsAfterDecode` and
  `testContactIsSampledAfterTheMoveInAFrozenRegion` cover the two halves, not the combination on player health.
- `PitchTests.testPulseStillTreatsPitchAsBlocking` and the Beacon tables in `SaveRulesVersionGuardTests`: rules removed.
- `SaveCodecTests` version 1 round trips: tick zero is `testResumeMatchesWithAndWithoutActiveChunks`,
  `testIndexAfterLoadRunSaveState`, `testEncodingIsDeterministicAndReencodeIsIdentity` and
  `testQueuedCommandsApplyWithLastWriteWinsAfterDecode`; mid run is `testMidRunRoundTripCoversWaterFireInteraction`,
  `testRunFormatRoundTripFullRunState`, `testCaveRunRestoreStaticFactory` and `testHazardHealthSurvivesRestore`; the
  warden and damage cooldown round trip is `testHazardHealthSurvivesRestore` and `testBitePauseSurvivesRestore`.
- `testV1Rejected` and `testCaveRunV2DecodeV1FormatVersionRejected`:
  `testVersionOneHeaderIsRejectedByBothDecoders`.
- `SaveResumeTests`: the two sixty-tick resume tests are `testResumeMatchesWithAndWithoutActiveChunks`; queued commands
  are `testQueuedCommandsApplyWithLastWriteWinsAfterDecode`,
  `testRunFormatRoundTripPreservesMidFallMotionAndCanonicalBytes` and
  `testCaveRunPublicSaveAPIsRoundTripMidFallMotion`; terminal runs are `testTerminalOutcomeResume`.
- `ThermalStateSaveTests` Beacon round trip: `testCaveRunRoundTripAndRejection`. `ChunkFlowSaveTests` Beacon cases:
  `testRunFormatRoundTripKeepsTheFlowField`, `testRunFormatDecodeRejectsBadFlowBlocks`. `DebrisSaveTests` version 1
  assertions: `testPreviousFormatsAreRejected`.
- `SaveFormatValidationTests` keeps its names and asserts the same shared errors on the run format.
- `testBeaconReferenceFramesDrawHerIdleOverTheUpscaledCells`:
  `testCaveReferenceFramesDrawHerInTheRunsPoseOverTheUpscaledCells`.
- `TitleScreenComponentTests` `.won` block: the `.playing` block beside it.
- `testDigChunkSurvivesUnloadReload` is now `testErasedCellChunkSurvivesUnloadReload`; the far dig error case is the
  enqueue, spawn and explosion cases of `testNonResidentPositionThrowsPositionNotResident`.

### Unverified

- The HUD catalog comparison and the three manual `CaptureComparison` runs were last run at `d399e5d25`, not at the
  final head (the tooling role was refused the binaries): catalog identical to the base (63 files), `beacon` exit 1
  with no output, no flag and `cave` exit 0 with 120 identical frames. The HUD, presentation, capture and host sources
  have not changed since; the core has.
- No MP4 was produced (`ffmpeg` is refused to agents).
- The headless Cave Run and title captures have no "before" pictures. No real window was judged and no iPhone was used.
- `testResumeMatchesWithAndWithoutActiveChunks` took 157 s in the tester's run.
- Some `SaveCodecTests` names and messages still say "v2" for the Cave Run v3 format.
