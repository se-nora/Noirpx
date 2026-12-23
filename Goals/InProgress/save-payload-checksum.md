---
id: save-payload-checksum
title: Detect any damaged save byte with a whole-file checksum
status: inprogress
priority: 30
complexity: 5
track: noita
depends: []
blocked-by: []
areas: [persistence-core]
runner: claude
---

## Why

PLAN.md pillar 4 (descent and run structure: a save resumes a run and never
rewinds a death) needs a damaged save to fail loudly. The canonical Cave Run
save (`SaveCodec.v7FormatVersion` = 7, `rulesVersion` 24, header in
`Sources/SimulationCore/Persistence/SaveCodec.swift`) is checked only by range
checks and a simulation digest that covers the world and RNG. State outside that
digest (per-cell `steamDragPhase`, queued commands, gameplay scalars, pickups)
can be damaged and still load as a valid but wrong run, with no Corrupted mark;
the run-save-resume close-out saw a flipped byte at the file midpoint load
normally. `docs/interfaces/save-format.md` ("Known limits") records the gap and
says a whole-file checksum is a format change.

## Scope

- `Sources/SimulationCore/Persistence/SaveCodec.swift` (`encodeRun`,
  `decodeRun`): a 64-bit FNV-1a checksum over header bytes 0-15 and the payload
  before it, written as the last 8 bytes of the declared payload. Placing it
  inside `payloadByteCount` leaves the 24-byte header, `SaveStore`'s header-only
  slot status and `SaveStore.maximumDataFileBytes` untouched. FNV-1a is already
  the codec family's hash (`SimulationSnapshot.digest`), has no platform
  dependency and no package, and any single changed byte changes its result
  (each step is a bijection of the state), so the one-byte-flip acceptance is a
  guarantee, not a probability. Verification runs after the header and size
  checks and before any payload parse.
- The format version bumps from 7 to 8 (the checksum is a layout change; the
  simulation rules do not change, so `rulesVersion` stays), and the 7 is
  rejected as `unknownFormatVersion(7)` like every older format (no migration).
  The constant named for the number is renamed with the cutover grep of every
  source, test and doc hit.
- `Sources/SimulationCore/Persistence/SaveError.swift`: a new
  `payloadChecksumMismatch(stored:recomputed:)`, classified `.damagedContent`
  in the exhaustive switch of `RunLoadFailureKind`
  (`Sources/GamePresentation/RunPersistenceFlow.swift`), so a failed load lists
  the slot as Corrupted with Delete. Trailing bytes after the declared payload
  stay rejected (`payloadSizeMismatch`).
- `docs/interfaces/save-format.md`: checksum layout, the error, and the "Known
  limits" sentence about corruption outside the digest rewritten as the current
  state. The Beacon v1 section keeps its limit; the codec's v1/v3/v4 paths are
  not changed.
- Other persistence work in `Goals/Todo/world-streaming-modified-chunk-persistence/`
  (`streamed-world-save-codec`) also frames saves in this area; whichever lands
  second uses the checksum helper written here, and the persistence-core area
  serializes them.
- Non-goals: the simulation digest, replay goldens and scenario fingerprints
  stay unchanged. No UI text change (the load-failure texts delivered by
  `run-save-resume` stay as they are). No autosave or backup, no `SaveStore`
  file-layout change.

## Acceptance

- A sweep flips each byte of a reference v8 save of a small world, one at a
  time, and gets `payloadChecksumMismatch` or a stricter earlier error on 100%
  of flips; a 3.5 MB save is swept at a stride plus its first and last 64
  bytes. The counts are quoted in the Result.
- Decoding and re-encoding a v8 save gives byte-identical output.
- A save with trailing bytes is rejected; a v7 save is rejected with
  `unknownFormatVersion(7)`.
- A host test shows `RunLoadFailureKind(payloadChecksumMismatch)` is
  `.damagedContent` and a damaged slot lists as Corrupted with Delete; one
  capture of a midpoint-flipped save on the title Continue picker is recorded.
- Release-build load and save time of a 3.5 MB save are measured before and
  after, and the numbers are quoted (Mac only; not iPhone evidence).
- The digest version, replay goldens and `Tests/ScenarioFingerprints/` are
  unchanged in the diff.
- A cutover grep for the retired format-version constant name shows only
  classified hits.
- `scripts/merge-goal.sh --checks full` passes.

## Result

Cave Run saves are now run format 8: an 8-byte FNV-1a 64 checksum over every
preceding byte ends the file and is verified after the header and size checks,
before parsing. A damaged save fails as `payloadChecksumMismatch` (or an
earlier header error) and its slot shows Corrupted with Delete.

**Existing format 7 saves no longer load** (`unknownFormatVersion(7)`, no
migration).

- Flip sweep, one byte at a time: small world 62,534 of 62,534 flips rejected;
  3,508,901-byte save 556 of 556 rejected (stride 8191 plus first and last 64
  bytes).
- On `main` before the change, 5,839 of 62,526 flipped bytes decoded.
- Decode and re-encode is byte-identical; trailing bytes are rejected.
- Mac Release, 3.5 MB, best of three: encode 32.0 -> 35.1 ms, decode
  44.5 -> 46.8 ms. The machine was loaded and runs vary widely, so the cost is
  approximate. Not iPhone evidence.
- Midpoint-flipped save in the headless Release app: after the load attempt,
  Continue shows slot 1 as Corrupted with Delete
  (`build/launch/flip2/after-load-attempt.png`).
- `rulesVersion` is 32 (the "24" above is stale) and unchanged; the digest
  version, replay goldens and `Tests/ScenarioFingerprints/` are unchanged.
- Cutover grep for `v7FormatVersion`: the only hit is this goal's own text (a
  record of the change).
- `streamed-world-save-codec`, listed as Todo under Scope, had already merged
  in 0.316.0 without a checksum. Follow-up: `streamed-save-checksum`.
- No showcase scenario: persistence only, no visible or behavioral simulation
  change.

Unverified:

- iPhone and iOS behavior and timing.
- Pressing Delete in the running app (the host test goes as far as the delete
  confirmation).
- A slot is marked only after a failed load (the picker reads header and
  sidecar by design). A damaged flags, rules-version or digest-version byte is
  rejected but can leave the slot unmarked.
- The checksum catches accidental damage, not deliberate tampering.
