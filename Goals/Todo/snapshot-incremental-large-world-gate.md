---
id: snapshot-incremental-large-world-gate
title: Binding dirty/live and precision gates on a large-world benchmark scene
status: todo
priority: 40
epic: performance
depends: [snapshot-incremental-6-perf-tests, snapshot-dirty-precision]
blocked-by: []
areas: [tests-infra]
complexity: 5
runner: claude
refinement-costs: 0.64
refinement-costs-general-purpose: 0.63
refinement-costs-manager: 0.01
---

## Why

Incremental snapshot publishing exists so that a large world costs in
proportion to what changed. Its gates run on 256x128 `cave_run` (32 chunks at
most) and on `sand_avalanche`, where nearly every live chunk is dirty. Neither
resembles the target case: a 1024x512 cave where the character disturbs a
small neighbourhood. At 256x128 the dirty/live ratio is dominated by the few
chunks around the character, so the 5% tripwire and the spurious-dirty bound
say little about a large world, and a regression that publishes a ring of
chunks too many would pass. `CaveRun1024x512Scene`
(`Sources/SimBenchmark/Scene.swift`) exists with a bounded input script but is
not part of the incremental benchmark or of any gate.

## Scope

- `CaveRun1024x512Scene` conforms to `IncrementalPublishingScene`
  (`Sources/SimBenchmark/IncrementalBenchmark.swift`) using the snapshot and
  dirty-chunk accessors `CaveRun` already exposes.
- `SimBenchmark --incremental` reports the scene with the same JSON keys as
  the existing two scenes.
- A gate test in `Tests/SimulationCoreTests/IncrementalSnapshotTests.swift`
  runs the scene and binds: reconstruction equals the full snapshot every
  tick, dirty/live-chunk P95, and spurious-dirty fraction. Thresholds are set
  from the measured values with a stated margin, after
  `snapshot-dirty-precision` has tightened dirty marking, and are no looser
  than the existing constants (`activeRatioTripwire`, the cave_run spurious
  bound) unless the measurement and reason are recorded next to them.
- Tier: a shortened run in the default tier only if it stays under 3 s in
  Release; the full measured run in the slow tier. No wall-clock assertion.
- PLAN.md Baselines records the local numbers (dirty/live P50 and P95,
  spurious fraction, bytes published per tick against a full snapshot).
- Files: `Sources/SimBenchmark/Scene.swift`,
  `Sources/SimBenchmark/main.swift` (scene list of the incremental mode),
  `Tests/SimulationCoreTests/IncrementalSnapshotTests.swift`, PLAN.md, README
  benchmark section.

Non-goals: changes to dirty marking or anything in `Sources/SimulationCore`
(a finding there becomes a Planning goal); the streamed world; the
`sand_avalanche` ratchets; time budgets.

Showcase: exempt (tests and benchmark tooling only).

## Acceptance

- `.build/release/SimBenchmark --incremental` lists the 1024x512 scene
  with dirty/live and spurious figures next to the two existing scenes, and
  its end digest equals the scene's non-incremental `--digest`.
- The gate test passes, and fails when its dirty/live threshold is set below
  the measured P95 locally (not committed), naming the scene and the measured
  value.
- `NOIRPX_SLOW_TESTS=1 python3 scripts/run-unit-tests.py` passes; the default tier
  has no test over 3 s in Release in `.build/noirpx-test-timings.tsv`.
- PLAN.md Baselines contains the measured numbers and the thresholds bound to
  them.
- Existing incremental output for `sand_avalanche` and `cave_run` is
  unchanged.

## Result

Written at delivery.
