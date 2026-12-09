---
id: save-payload-checksum
title: Detect any damaged save byte with a whole-file checksum
status: planning
priority: 30
complexity: 5
track: noita
depends: []
blocked-by: []
areas: [persistence-core]
runner: claude
---

## Why

PLAN.md requires explicit save failure handling. Today the v5 save is checked
only by range checks and a simulation digest that covers the world and RNG.
State outside that digest (for example per-cell `steamDragPhase`, queued
commands, gameplay scalars) can be damaged and still load as a valid but wrong
run, with no Corrupted mark. The run-save-resume close-out observed this when a
flipped byte at the file midpoint loaded normally.
`docs/interfaces/save-format.md` records the limit and says a whole-file
checksum is a format change.

## Scope

- A 64-bit checksum over the header (bytes 0-15) and the whole payload, stored
  in the save. This means a format version 6 and a `SaveCodec.rulesVersion`
  bump; v5 saves are then rejected like every older format (no migration).
- A new `SaveError.payloadChecksumMismatch`, classified as damaged content so
  the slot shows Corrupted with Delete. Trailing bytes after the payload are
  rejected.
- Update `docs/interfaces/save-format.md` (checksum layout, error, the limit it
  removes) in the same change.
- Refinement decides: the checksum algorithm (deterministic, no platform
  dependency, no new package), and whether the load-time cost on a 3.5 MB save
  is acceptable.
- Non-goals: the simulation digest, replay goldens and scenario fingerprints
  stay unchanged. No UI text change (`save-error-player-messages` owns that).
  No autosave or backup.

## Acceptance

- [ ] A sweep that flips each byte of a reference v6 save one at a time (or a
      sample the architect justifies) gets `payloadChecksumMismatch`, or a
      stricter earlier error, on 100% of flips. The count is quoted in the
      Result.
- [ ] Decoding and re-encoding a v6 save gives byte-identical output.
- [ ] A save with trailing bytes is rejected; a v5 save is rejected with
      `unknownFormatVersion(5)`.
- [ ] A damaged slot lists as Corrupted with Delete. Shown by a host test, plus
      one capture of a midpoint-flipped save on the title Continue picker.
- [ ] Release-build load and save time of a 3.5 MB save are measured before and
      after, and the numbers are quoted (Mac only; not iPhone evidence).
- [ ] The digest version, replay goldens and `Tests/ScenarioFingerprints/` are
      unchanged in the diff.
- [ ] `merge-goal.sh --checks full` passes.

## Result
