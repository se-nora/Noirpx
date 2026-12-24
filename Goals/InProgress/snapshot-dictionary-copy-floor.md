---
id: snapshot-dictionary-copy-floor
title: Remove the per-tick copy of the snapshot chunk dictionary
status: inprogress
priority: 60
complexity: 5
track: perf
depends: []
blocked-by: []
areas: [sim-engine]
runner: claude
---

## Why

After the publish-path work, the one remaining in-scope allocation on the
streamed scene is a copy of the `all` dictionary each tick: 32,896 B for 204
chunks, about 42% of the 78,805 B per tick measured at app retention.

Retention keeps snapshots N and N-1 alive while N+1 is built, so the first
changed entry written in a tick finds the dictionary storage shared and copies
it once. A build that changes no entry never copies it.

Removing the copy needs one of:

- a class box (or a persistent structure) behind `IncrementalChunks.all` in
  `Sources/SimulationCore/Session/SimulationSnapshot.swift`, whose contract
  stays as it is: digest, equality, `fullChunks` order and `chunk(at:)`;
- a dictionary ring that does not block spare reuse.

PLAN.md records the alternatives already rejected for the assembly cache (a
generation or tick stamp per value or per box, a process-wide atomic counter, a
per-table identity token, copy-on-divergence of the box, a cross-thread buffer
pool, a new representation of `all`); a design here must not reintroduce them
and must say how it differs.

This goal is optional and low priority.

## Scope

- Measure the floor first: the copy per tick and its share of the streamed and
  cave totals with `SimBenchmark --snapshot-attribution`.
- Pick the design that keeps every published snapshot immutable and equal
  buffer identities implying equal content, and implement it, or show with
  measurements why no design can remove the copy without a cost elsewhere that
  outweighs it.
- Lower `SceneKind.allBytesPerTickBudget` in
  `Sources/SimBenchmark/SnapshotChurnBenchmark.swift` to 110% of the new
  measured values.

## Acceptance

- The per-tick dictionary copy is gone from the streamed scene's attribution, or
  the Result gives the measured reason it cannot be removed.
- The determinism and digest tests pass unedited; `scripts/replay-gate.sh` and
  `scripts/phased-replay-gate.sh` pass with no golden re-recorded;
  `SimBenchmark --digest` matches `main`.
- A held snapshot is unchanged after later ticks (existing immutability tests
  pass unedited).
- The budgets are lowered to 110% of the new values and
  `SimBenchmark --snapshot-churn` passes.
- `SimBenchmark --phased` P50 tick is not worse than `main` on any scene (local
  Release numbers, recorded in the Result).

## Out of scope

- Allocations inside `Simulation.advance` and the run wrappers
  (`run-wrapper-per-tick-allocations`).
- Changes to the snapshot digest or the save format.

## Result

Written at delivery.
