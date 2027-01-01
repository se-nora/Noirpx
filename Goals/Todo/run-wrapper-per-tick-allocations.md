---
id: run-wrapper-per-tick-allocations
title: Remove the per-tick allocations in Simulation.advance and the run wrappers
status: todo
priority: 30
complexity: 6
epic: performance
depends: [phased-benchmark-ab-comparison]
blocked-by: []
areas: [sim-engine, sim-rules]
runner: claude
---

## Why

With the snapshot publish path allocation-lean, the cave scene still allocates
about 129.5 KB per tick at app retention (the streamed scene about 78.8 KB).
About 99% of the cave figure lies inside `Simulation.advance` and the cave run
wrapper, not in snapshot assembly. In the cave advance window:

- allocations made on other threads (worker dispatch) are about 51%;
- small blocks are about 31%.

These shares were measured when each tick still built sets of the witch's body
cells. `larger-witch-body` removed those sets: the run rules ask
`FixtureCharacter.bodyRect`. Measure again before choosing what to remove.

`SimBenchmark --snapshot-attribution` prints one window per phase and `sizes`
lines that list the individual block sizes of the last tick; those are the
starting point for naming each source.

`sim-allocation-free-tick` owns the `Simulation.advance` hot loop. This goal
shares its `areas` so the two never run at the same time.

## Scope

- Attribute every source above 1% of the cave and of the streamed per-tick
  total with the file, function and block size, using `--snapshot-attribution`.
- Remove the run-wrapper sources.
- Leave hot-loop allocations that `sim-allocation-free-tick` and its sub-goals
  own to that goal; record each one handed over by name in the Result.
- Lower `SceneKind.allBytesPerTickBudget` in
  `Sources/SimBenchmark/SnapshotChurnBenchmark.swift` (cave 142,452, streamed
  86,684 today) to 110% of the new measured values.

## Acceptance

- Every source above 1% of the cave and streamed totals is listed in the Result
  with its attribution, and each one outside the hot loop is removed or has a
  stated reason it stays.
- Behavior is identical: existing character and collision tests pass unedited.
- The two budgets are set to 110% of the new values and
  `SimBenchmark --snapshot-churn` passes both.
- `scripts/replay-gate.sh` and `scripts/phased-replay-gate.sh` pass with no
  golden re-recorded; `SimBenchmark --digest` matches `main`.
- `INSTRUCTIONS` of `SimBenchmark --phased` is at most 1% above `main` on every
  scene: medians of at least three alternating runs per side, with
  `scripts/compare-simbenchmark.py`. P50 is recorded for information only, because wall time cannot decide
  5% on this machine (local Release figures, not iPhone evidence).

## Out of scope

- The `Simulation.advance` hot-loop allocations owned by
  `sim-allocation-free-tick`.
- Snapshot dictionary copying (`snapshot-dictionary-copy-floor`).

## Result

Written at delivery.
