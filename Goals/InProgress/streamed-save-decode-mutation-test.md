---
id: streamed-save-decode-mutation-test
title: Mutation-test the streamed-run save decoder
status: inprogress
priority: 30
complexity: 4
track: noita
depends: [streamed-world-save-codec]
blocked-by: []
areas: [persistence-core]
runner: claude
---

## Why

The streamed-run decoder (`Sources/SimulationCore/Persistence/StreamedRunCodec.swift`,
format "NRSW" version 1) is fail-closed by targeted tests and review only; no
random damaged input has been run through it. A payload that is damaged yet
passes the header and range checks must fail with an error, not trap or load a
run that traps on a later tick. A whole-file checksum (`save-payload-checksum`)
does not cover this: a file with a valid checksum can still be inconsistent.

## Scope

- A test under `Tests/SimulationCoreTests/`: seeded mutations (byte flips,
  truncations, extensions, length and count fields set to boundary values) of
  reference streamed saves, each decoded and, when accepted, advanced for a
  bounded number of ticks.
- Fixes in the decoder for any trap, unbounded allocation or hang it finds.
- Non-goals: a checksum, a format change, the Cave Run codec.

## Acceptance

- A fixed seed and mutation count run in the quick test suite without a trap;
  every rejected input gives a `StreamedRunSaveError`, and every accepted one
  advances without trapping. The counts of rejected and accepted inputs are
  quoted in the Result.
- Each defect found has a regression test with its exact input.
- `scripts/merge-goal.sh --checks full` passes.

## Result

Written at delivery.
