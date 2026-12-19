---
id: bench-cave-run-1024-outcome
title: Make the cave_run_1024x512 benchmark scene finish its 600 ticks
status: inprogress
priority: 20
complexity: 4
track: perf
depends: []
blocked-by: []
areas: [perf, tests-infra]
runner: opencode
---

## Why

PLAN.md pillar 7 (scale and performance) budgets the largest cave-run scene,
but it is unmeasured: `cave_run_1024x512`
(`Sources/SimBenchmark/Scene.swift`, `CaveRun1024x512Scene`, seed 42) leaves
`.playing` at tick 261 under the scan schedule, phased 1 and phased 4, so
release `SimBenchmark` aborts with "cave_run_1024x512: outcome is not .playing
at tick 261" and prints no SCENE line, and `--digest` exits 1 at the same tick
(`70d57367`, PLAN.md baselines). The scene is exempt from the failure in
`SimBenchmark --allocations` only through `allocationNotPlayingExemptScenes`
(`Sources/SimBenchmark/AllocationBenchmark.swift:44`), whose own comment says
this goal removes it. Three rows of PLAN.md's allocation baseline (lines
382-384) and README's unavailable text (around lines 624-646) exist
only because of it.

## Scope

- Find why the character leaves `.playing` at tick 261 at seed 42, 1024x512
  (death, exit band, fall). Read the outcome and position at that tick; do not
  guess.
- Fix the scene in `Sources/SimBenchmark/Scene.swift` (input script, spawn
  handling or seed; a seed that stops surviving is investigated, not swapped
  for another without the cause stated). Change simulation rules only if the
  cause is a real game bug, as a separate goal.
- Remove `allocationNotPlayingExemptScenes` and its line handling (the
  `UNAVAILABLE=not_playing` line and the tests that pin the exemption in
  `Tests/SimulationCoreTests/SimBenchmarkAllocationRunTests.swift`), so any scene
  leaving `.playing` exits 1.
- `PLAN.md`: replace the three unavailable rows of the allocation baseline with
  measured values carrying their own commit and date; remove the unavailable
  text from `README.md`.
- Non-goals: other scenes, simulation rules, goldens of other scenes.

## Acceptance

- `swift run -c release SimBenchmark` exits 0 and prints a SCENE line for
  cave_run_1024x512 covering 600 measured ticks.
- A test asserts the scene stays `.playing` through its input script under scan,
  phased 1 and phased 4.
- `SimBenchmark --allocations` prints 27 measured lines with `TICKS=540` and no
  unavailable line; a scene leaving `.playing` exits 1.
- `SimBenchmark --digest` prints 9 `DIGEST=` lines; the other 8 are unchanged.
- The cause is stated in `## Result`; `scripts/checks.sh <wt> --full` passes.

## Result

Written at delivery.
