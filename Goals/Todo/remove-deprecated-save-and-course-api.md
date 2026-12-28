---
id: remove-deprecated-save-and-course-api
title: Delete the deprecated CaveRun save API and BeaconRun course constants
status: todo
priority: 70
track: core
depends: [save-creature-id-allocator-overflow]
blocked-by: []
areas: [simulation-core, persistence, persistence-core, beacon-run, docs-interfaces]
runner: claude
complexity: 4
---

## Why

The project keeps no backward-compatibility paths, yet `SimulationCore` still declares deprecated public members that
only tests call:

- `BeaconRun.beaconPositions`, `goalPosition` and `ventX` (`BeaconRun.swift:13-22`): fixed-course values. Their only
  caller is `BeaconLegacyAPITests`.
- `CaveRun.encodedCaveRun()`, `makeSaveState() -> [UInt8]?` and `loadCaveRun(from:)` (`CaveRun.swift:2147-2192`).
  The app saves with `makeSaveState(wandRuntime:)` and loads with `restore(from:)`.

`loadCaveRun(from:)` is also the only caller in `Sources` of `Simulation.loadRunSaveState` (`Simulation.swift:907`),
which would be left serving tests only.

## Scope

- First search `Sources`, `AppleHost` and every open goal for these seven members. Keep and report any that an open goal
  plans to use. On 2026-12-28 no open goal names one.
- Delete the six deprecated members and `Simulation.loadRunSaveState`.
- Keep `Simulation.encodedCaveRun(...)` and `Simulation.loadCaveRun(from:expectedDigest:)` (same names, not deprecated,
  used by replay and world-only tests) and `SaveCodec.encodeRun(_: CaveRun)`.
- Remove every `@available(*, deprecated)` annotation on the tests that call these members.
- Port or delete each test, keeping every assertion about behaviour that still exists:
  - `BeaconLegacyAPITests`: keep, under a name that says what it pins, that seed 42 (the default course) has beacons
    (22,0) and (92,0), goal (130,0) and vent 123...129, and that another seed differs; write the values as literals.
  - `CasterTests.testDeprecatedSavePathsRefuseLivingHexmage`: delete; `testSaveRefusesLivingHexmage` covers both
    remaining paths.
  - `SaveCodecTests.testCaveRunV2EndToEndResumeEquivalenceViaCaveRun`: port to `makeSaveState(wandRuntime:)`,
    `encodeRun`, `decodeRun`, `restore`, keeping the continued-tick comparison.
  - `SaveCodecTests.testCaveRunV2LoadAtomicityOnDigestMismatch` and `...OnPayloadCorruption`: port to assert that
    `decodeRun` throws `SaveError.digestMismatch` for the same corrupted bytes.
  - `CaveRunTests.testRunModifiersHardcoreMakeSaveStateReturnsNil`: port to `makeSaveState(wandRuntime:)`.
  - `MaterialVelocitySaveTests.testCaveRunPublicSaveAPIsRoundTripMidFallMotion`: port; keep the format version,
    character, motion state and next-tick snapshot assertions.
  - The legacy-load tests in `CharacterKickTests`, `CreaturePathfindingTests`, `WitchBodyRunTests` and
    `WitchHatRunTests`: delete only after checking that a `restore` test in the same file asserts the same property
    (cooldown 0, cold path, placed body, worn hat); port the assertion otherwise.
  - Tests of `loadRunSaveState` (`AllocatedSlotIndexTests`, `ChunkFlowSaveTests`, `DebrisSaveTestCase`,
    `PhasedScheduleTests`, `StreamedWorldErrorTests`): assert through `CaveRun.restore` where `restore` does the same
    check (allocated-chunk index, invalid flow field, invalid debris, schedule); drop only assertions about mutating
    an existing `Simulation`. If `restore` lacks a check that `loadRunSaveState` has (for example duplicate chunks),
    report it in `## Result`.
- Update `docs/interfaces/beacon-run.md`, `save-format.md`, `cave-world-and-cave-run.md` and
  `core-grid-commands.md`.

Out of scope: save format, rules and digest versions, `restore` behaviour, gameplay.

## Acceptance

- `grep -rnE "BeaconRun\.(beaconPositions|goalPosition|ventX)|loadRunSaveState" Sources Tests AppleHostTests docs` and
  `grep -rn "available(\*, deprecated" Sources Tests` find nothing; the only `encodedCaveRun` and `loadCaveRun` left
  are the `Simulation` ones, and no `makeSaveState()` without arguments remains.
- `## Result` lists each removed test with the test that now covers its behaviour.
- All tests pass, `NOIRPX_WARNING_GATE=1 scripts/checks.sh <worktree> --quick` exits 0, and scenario fingerprints and
  save bytes are unchanged.

No showcase scenario: this is a cleanup with no visible change.
