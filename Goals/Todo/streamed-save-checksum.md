---
id: streamed-save-checksum
title: Detect any damaged byte in a streamed-run save
status: todo
priority: 30
complexity: 5
track: noita
depends: [save-payload-checksum]
blocked-by: []
areas: [persistence-core]
runner: claude
---

## Why

PLAN.md pillar 4 needs a damaged save to fail loudly. Cave Run saves end in a
whole-file checksum, but a streamed run ("NRSW" version 5,
`Sources/SimulationCore/Persistence/StreamedRunCodec.swift`) has only
structural and range checks and stores no digest. A changed material, seed or
health byte that stays in range can load as a different run, and a damaged
blueprint id can read as "save is from another game version".

## Scope

- End the NRSW file with the 8-byte `SaveChecksum` (FNV-1a 64 over every
  preceding byte), reusing the existing helper. Verify it after the input
  length, magic, format version and terrain version checks and before any
  section is parsed.
- Bump the format version from 5 to 6; version 5 is refused as
  `unknownFormatVersion(5)`, with no migration.
- Add a `StreamedRunSaveError` checksum case that reads as "save is damaged"
  and marks the slot Corrupted.
- Raise `maximumEncodedByteCount` and `SaveStore.maximumStreamedDataFileBytes`
  (`Sources/GamePersistence/SaveStore.swift`) by 8 with their pinning tests.
- Update the NRSW section of `docs/interfaces/save-format.md` and the version
  mention in `docs/interfaces/liquid-flow-velocity.md`.
- Mutated files must be resealed to reach the parser
  (`streamed-save-decode-mutation-test`): provide a test helper for that and
  say so in `save-format.md`. If that test has landed, its mutations also run
  resealed.
- Non-goals: the Cave Run and Beacon formats, the simulation digest, replay
  goldens, scenario fingerprints, UI text, slot file layout, tamper protection.

## Acceptance

- Flipping each byte of a small reference streamed save, one at a time, is
  rejected on 100% of flips; if the smallest valid save is too large for the
  quick suite, a stride plus every byte of the header, run, character, vitals
  and wand sections and the last 64 bytes is swept instead. The counts are
  quoted in the Result.
- A test changes one in-range byte that version 5 accepted and gets the
  checksum error; the acceptance on version 5 is recorded in the Result.
- Decoding and re-encoding a version 6 save is byte-identical; trailing bytes
  are rejected; a version 5 save fails with `unknownFormatVersion(5)`.
- A host test loads a streamed slot with one flipped content byte and the slot
  then lists as Corrupted with Delete.
- `StreamedSaveHeavyDigBenchmark` encode and decode medians are quoted before
  and after (Mac only; not iPhone evidence).
- The digest version, replay goldens and `Tests/ScenarioFingerprints/` are
  unchanged in the diff.
- `scripts/merge-goal.sh --checks full` passes.

## Result

Written at delivery.
