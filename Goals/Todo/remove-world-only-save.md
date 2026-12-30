---
id: remove-world-only-save
title: Delete the world-only save that only tests use
status: todo
priority: 60
epic: saves
depends: [cave-run-save-one-owner]
blocked-by: []
areas: [persistence-core, sim-engine]
runner: claude
complexity: 5
---

## Why

Beside the **Cave Run save** there is an older format that holds only the world and the character: `encodeCaveRun` and
`decodeCaveRun` in the save codec, called by `Simulation.encodedCaveRun(...)` and
`Simulation.loadCaveRun(from:expectedDigest:)`. The app never writes or reads it; only tests do. Every change to saved
world state has to be made in it too, for nothing. The project keeps no production code that only tests call. The
player sees no change.

## Scope

- First search `Sources`, `AppleHost`, `scripts` and the open goals for a user of these four functions. Stop and report
  if the app has one. On 2026-12-30 there is none.
- Delete the four functions, the types, version numbers and helpers that only they use, and their errors if nothing else
  throws them. Keep what the Cave Run save and the streamed run save share.
- Bytes in this old format are still refused with an explicit error by the Cave Run save, by `StreamedRunCodec` and by
  `SaveSlotMetadataExtraction`. Keep one test for each, on a short hand-written header.
- Move each test to the path the program runs:
  - Tests of saved world state (`SaveCodecTests`, `ChunkFlowSaveTests`, `LavaQuenchTests`, `AudioContactDetectionTests`,
    `AllocatedSlotIndexTests`, `PhasedScheduleTests`) save and load a `CaveRun`. Delete one only when a Cave Run save
    test already asserts the same property.
  - `transplantBeforeFirstTick` (`PhasedReplaySupport.swift`) rebuilds a simulation under another schedule. Build that
    `Simulation` directly from its chunks and commands instead of through a save.
  - `StreamedWorldErrorTests` drops the cases for the deleted functions.
- Update `docs/interfaces/save-format.md`, `core-grid-commands.md` and any other doc that describes the format.

Out of scope: the Cave Run save's bytes and versions, the streamed run save, gameplay.

## Acceptance

- `grep -rnE "encodeCaveRun|decodeCaveRun|encodedCaveRun|loadCaveRun" Sources Tests AppleHost AppleHostTests docs` finds
  nothing.
- The golden digests in `GoldenDigests` do not change.
- Cave Run save bytes for one fixed run are equal before and after; `## Result` gives the digest.
- `## Result` lists each removed test with the test that now covers its behaviour.
- `NOIRPX_WARNING_GATE=1 scripts/checks.sh <worktree> --full` exits 0, and scenario fingerprints do not change.

No showcase scenario: this is a cleanup with no visible change.
