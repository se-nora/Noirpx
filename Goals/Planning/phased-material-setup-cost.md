---
id: phased-material-setup-cost
title: Attribute and shrink the serial setup of the phased material pass
status: planning
priority: 40
complexity: 6
track: perf
depends: [sim-parallel-post-passes]
blocked-by: []
areas: [sim-engine]
runner: claude
---

## Why

`SimBenchmark --tick-passes` puts the `materialSetup` row at 18.7% of the P50
tick on `cave_run_512x256` (297 µs over four phases), four workers, median of
three runs on a heavily loaded local Mac; the runs span 17.9 to 19.6% (PLAN.md,
"Serial share of a phased tick"). It is 9.5% on `idle_cave` and at most 1.8% on
the dense scenes.

The row covers gathering and sorting the source chunks, building each phase's
units, adding every chunk they can reach and resolving the neighbourhoods.
Adding a writable chunk copies any of its arrays that a snapshot still shares.
How the time divides between these steps is unmeasured.

Three earlier runs with a release test build gave 20.2, 20.0 and 13.6% on
`cave_run_512x256`. The 13.6% run had the lowest load (1-minute load average
about 16 to 17, against 37 to 44 for the other two), so the share may be under
the 15% threshold on a quiet machine.

## Scope

- Confirm the share on a quiet machine before optimising.
- Measure first: split the row into source gathering, unit building, entry
  creation (array copies apart) and neighbourhoods, on `cave_run_512x256`.
- Make the largest step cheaper on one thread if that is possible.
- If it stays expensive, try it on the workers: tile lists per fixed block of
  source chunks joined in block order, entry indices assigned by the owner in
  that order, arrays of separate entries made unique in parallel. The four
  setups stay separate, because each needs the acting rows merged by the phase
  before. Compare the gain with the added dispatch cost, since one setup is only
  about 75 µs.

Non-goals: tile size, phase count, rules, and what the workers do.

## Acceptance

- `## Result` lists each step with its P50 and share on `cave_run_512x256`.
- The row is cheaper on `cave_run_512x256`, shown by instructions retired for a
  serial change and by P50 for a parallel one, and no dense scene gets slower;
  or the Result says why it stays.
- `SimBenchmark --digest` matches `main`, and the phased digests are equal on 1,
  2 and 4 workers.
- `scripts/phased-replay-gate.sh` passes with no golden re-recorded.

## Result

Written at delivery.
