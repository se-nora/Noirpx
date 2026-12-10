---
id: bench-cave-run-1024-outcome
title: Make the cave_run_1024x512 benchmark scene finish its 600 ticks
status: planning
priority: 20
complexity: 3
track: perf
depends: [sim-allocation-meter]
blocked-by: []
areas: [perf]
runner: claude
---

## Why

Release SimBenchmark aborts with "cave_run_1024x512: outcome is not .playing at
tick 261" (seen on agent/audio-material-contact, with and without
`--audio-sink`, whose plain simulation matches its base), so the largest
cave-run scene prints no SCENE line and the 1024x512 budget goes unmeasured.
Also reproduced on 8501a59f (sim-allocation-meter claim commit) under scan,
phased 1 and phased 4, all at tick 261. `--allocations` reports the scene as
`UNAVAILABLE=not_playing`.

## Scope

- Reproduce on current main with `swift run -c release SimBenchmark`; find why
  the character leaves `.playing` (death, exit, fall) at seed 42.
- Fix the scene (inputs, spawn handling, or seed) in `Sources/SimBenchmark`;
  change simulation rules only if the cause is a real game bug, as a separate
  goal.
- Non-goals: other scenes, simulation rules, goldens.

## Acceptance

- `swift run -c release SimBenchmark` exits 0 and prints a SCENE line for
  cave_run_1024x512 covering 600 measured ticks.
- A test asserts the scene stays `.playing` through its input script.
- The cause is stated in `## Result`; `scripts/checks.sh <wt> --full` passes.
- The scene stays `.playing` under scan, phased 1 and phased 4.
- The `--allocations` exempt set and its line handling are removed, so any
  scene leaving `.playing` exits 1; `--allocations` prints 27 measured lines
  with `TICKS=540`.
- The 3 unavailable rows in PLAN.md's allocation baseline are replaced by
  measured values with their own commit and date, and the unavailable text in
  README is removed.
- `--digest` prints 9 `DIGEST=` lines; the other 8 are unchanged.

## Result

(not started)
