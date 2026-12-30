---
id: cave-run-save-one-owner
title: Give the Cave Run save one owner
status: todo
priority: 32
track: core
depends: [save-creature-id-allocator-overflow, beacon-run-removal, snapshot-publisher]
blocked-by: [run-owns-wand-goal-not-queued-yet]
areas: [persistence-core, sim-engine, simulation-worker, app-host]
runner: claude
complexity: 8
---

## Why

Four places have to agree before a **Cave Run** can be saved and resumed: `RunSavePreparation` fills in the wand state,
`SaveCodec` checks and writes a `RunSaveState`, `SimulationWorker` puts the wand back by hand, and `CaveRun.restore`
repeats most of the decoder's checks. A new saved field has to be added in each of them, and a check changed in one
copy silently differs from the other. This is the reliability side of PLAN.md: a save either resumes the same run or
says why not. The player sees no change.

After this goal one module owns the **Cave Run save**: everything kept so that a Cave Run and its wand can be resumed
later. Callers make two calls and never see the parts.

Decisions by the project owner (2026-12-30):

- The module covers the Cave Run save only. The streamed run save keeps its own module, `StreamedRunCodec`.
- Cave Run, and so this save, stays until the streamed run is mature enough to replace it.
- A run owns its wand, and the wand is part of the save. The wand state that a save drops today stays dropped here, so that the bytes do not
  change; `cave-run-save-live-wand` fixes that.
- The decoder's checks are the ones that stay. The second copy in `CaveRun.restore` goes.
- Save code that only tests use goes.

This goal builds on the goal that moves the wand into the run (the only copy, for both run kinds). `blocked-by` stands
in for that goal until it is queued; then its id goes into `depends` and the block is cleared.

This goal replaces `remove-deprecated-save-and-course-api` and carries its work.

## Scope

Line numbers are from 2026-12-30; search again before editing.

### 1. The two calls

- Rename `SaveCodec` to `CaveRunCodec`, to match `StreamedRunCodec`, in code, tests, docs and the open goals that name it.
- Save takes the run and load returns the run, wand included:

  ```swift
  public func encode(_ run: CaveRun) throws -> [UInt8]
  public func decode(_ bytes: [UInt8], schedule: SimulationSchedule) throws -> CaveRun
  ```
- `encode` fills in the wand state that `RunSavePreparation.saveState` fills in today
  (`Sources/GamePresentation/RunPersistenceFlow.swift:27-68`). `decode` does what `SimulationWorker` does by hand after
  `decodeRun` (`AppleHost/SimulationWorker.swift:723-745`).
- `RunSaveState`, its part types, `CaveRun.makeSaveState(wandRuntime:)` and `CaveRun.restore(from:schedule:)` stop being
  public. Keep them internal where the module needs them.
- The refusals for hardcore and dead runs stay in `RunSavePreparation`, in today's order (hardcore first), and still
  come before any encoding.
- What `StreamedRunCodec`, `StreamedRunSaveReader` and `StreamedRunSaveLimits` share with this module (`Encoder`,
  `isValidMotion`, `WandSaveState`, the spell slot and debris sizes) stays shared. Do not copy it.
- Leave the codec's implementation in one piece. Do not split it by creature, wand or sanctuary: it goes away with Cave
  Run.

### 2. One copy of the checks

- For each check in `CaveRun.restore` (`CaveRun.swift:2248-2597`), find its twin on the decode path. Where the twin
  refuses the same values with the same error, delete the copy in `restore`. Where the two differ, keep the stricter
  behaviour in the decoder and list the difference in `## Result`.
- Checks found only in `restore` stay there: creature bite pause range, living casters (`.creatureWand`), sanctuary
  biome name, `worldMetadataMismatch` against the generated world, `malformedChunk`, boss door material.
- Bytes that fail several checks still report the same first error.

### 3. Code that only tests use

- Delete `encodeRun(_: CaveRun)`, which writes empty wand state, the deprecated `CaveRun.encodedCaveRun()`,
  `makeSaveState() -> [UInt8]?` and `loadCaveRun(from:)`, and `Simulation.loadRunSaveState`.
- Keep the world-only save (`encodeCaveRun`, `decodeCaveRun`, `Simulation.encodedCaveRun(...)` and
  `Simulation.loadCaveRun(from:expectedDigest:)`); `remove-world-only-save` deletes it.
- Remove every `@available(*, deprecated)` annotation on tests of these members.

### 4. Tests

- Tests save and load through the two calls. A test that needs a bad save alters a `RunSaveState` inside
  `SimulationCore` or patches bytes, then uses the real `decode`. Add no production code for tests.
- Keep every assertion about behaviour that still exists. In particular:
  - `CasterTests.testDeprecatedSavePathsRefuseLivingHexmage`: delete; `testSaveRefusesLivingHexmage` covers it.
  - `SaveCodecTests.testCaveRunV2EndToEndResumeEquivalenceViaCaveRun`: port, keeping the continued-tick comparison.
  - `SaveCodecTests.testCaveRunV2LoadAtomicityOnDigestMismatch` and `...OnPayloadCorruption`: port to assert
    `SaveError.digestMismatch` for the same corrupted bytes.
  - `CaveRunTests.testRunModifiersHardcoreMakeSaveStateReturnsNil`: assert the hardcore refusal where it is made.
  - `MaterialVelocitySaveTests.testCaveRunPublicSaveAPIsRoundTripMidFallMotion`: port with its format version,
    character, motion and next-tick assertions.
  - Legacy-load tests in `CharacterKickTests`, `CreaturePathfindingTests`, `WitchBodyRunTests` and `WitchHatRunTests`:
    delete only when a load test in the same file asserts the same property; port otherwise.
  - Tests of `loadRunSaveState` (`AllocatedSlotIndexTests`, `ChunkFlowSaveTests`, `DebrisSaveTestCase`,
    `PhasedScheduleTests`, `StreamedWorldErrorTests`): assert through `decode`. Drop only assertions about changing an
    existing `Simulation`. Report any check that `decode` lacks.
  - `RunLoadOffMainHostTests` (altered world spawn) and `RunSavePermadeathHostTests` (an already dead run) build their
    bytes from an internal state; both cases stay covered.

### 5. Docs

- `docs/GLOSSARY.md`: **Cave Run save**, "everything kept so that a **Cave Run** and its wand can be resumed later";
  the other kind is the **streamed run save**.
- `docs/interfaces/save-format.md` (ownership, public interface), `cave-world-and-cave-run.md`,
  `core-grid-commands.md` and every other doc that names `SaveCodec` or the deleted members, in the present tense.

Out of scope: byte layout, format, rules and digest versions, gameplay, the streamed run save's behaviour, saving more
wand state, saving casters (`creature-wand-state-persistence`), splitting the codec.

## Acceptance

- Save bytes do not change. Before editing, record the bytes that the app's save path writes for at least five runs: a
  fresh run, one mid-fall, one mid-cast with mana spent and cooldowns running, one with two wands, and one with
  creatures, debris and a visited sanctuary. The finished branch writes the same bytes, and each run loaded from the old
  bytes has an equal `sessionDigest` after 300 more ticks. `## Result` gives the runs and digests.
- `## Result` has a table of every check that was in `restore`: its error, its twin in the decoder, and whether it was
  deleted or kept.
- `RunSaveState` is not public, and nothing in `Sources/GamePresentation` or `AppleHost` names it, `WandRuntimeState`
  or `restoreRuntimeState` for saving or loading a Cave Run.
- These find nothing: `grep -rnwE "SaveCodec|loadRunSaveState" Sources Tests AppleHost AppleHostTests docs`,
  `grep -rn "available(\*, deprecated" Sources Tests`. The only `encodedCaveRun` and `loadCaveRun` left are the
  `Simulation` ones.
- `RunLoadFailureKind` gives every bad save the same player message as before.
- `## Result` lists each removed test with the test that now covers its behaviour.
- `NOIRPX_WARNING_GATE=1 scripts/checks.sh <worktree> --full` exits 0, and scenario fingerprints do not change.

No showcase scenario: this is a refactor with no visible change.
