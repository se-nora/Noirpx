---
id: benchmark-cave-run-script-seed-survival
title: Declare and pin the seeds the cave_run benchmark script survives
status: inprogress
priority: 60
track: test
depends: [snapshot-incremental-6-perf-tests, slow-tier-failures]
blocked-by: []
areas: [tests-infra]
complexity: 3
---

## Why

`CaveRunScene` (`Sources/SimBenchmark/Scene.swift`) drives the character with
one fixed 600-tick input script for every seed. Whether the character lives
through a measured run therefore depends on the generated cave, and nothing
states which seeds are valid. The slow-tier precision gate
`testDirtyChunkPrecisionSlowTier`
(`Tests/SimulationCoreTests/IncrementalSnapshotTests.swift`) gates cave_run on
seeds 42 and 123 only, because seed 999 dies at tick 152 under the script, and
PLAN.md carries that as an open note. A benchmark seed whose run ends early
measures a different workload without saying so, and a later generator change
can silently kill a gated seed the same way.

## Scope

- Measure, after `slow-tier-failures` (its spawn-room and landing-floor fixes
  change early survival), which of a fixed candidate list of seeds keeps the
  character alive for the full incremental measurement (1000 ticks at
  256x128). Seed 999 is measured first.
- Record the result as a named constant on `CaveRunScene` listing the
  supported seeds, with a comment stating the survival criterion. The input
  script itself does not change: the default-seed `SimBenchmark --digest`
  output stays byte-identical.
- A test pins that every supported seed ends the measured run with the
  character alive, so a generator change that kills one fails with the seed
  named. It runs in the default tier only if it stays under 3 s in Release,
  otherwise in the slow tier.
- `testDirtyChunkPrecisionSlowTier` takes its cave_run seeds from the constant
  and covers at least three.
- If seed 999 still dies: record tick, position and damage source in the
  goal's `## Result`. A death caused by a breach of a cave generator contract
  (spawn safety, hazard sealing) is reported as a finding with a new Planning
  goal; it is not fixed here and the seed is not swapped silently.
- PLAN.md (the cave_run seed 999 note) and the README benchmark section state
  the supported-seed rule.
- Files: `Sources/SimBenchmark/Scene.swift`,
  `Tests/SimulationCoreTests/IncrementalSnapshotTests.swift`, PLAN.md,
  README.md.

Non-goals: a per-seed or adaptive input script; any change to
`Sources/SimulationCore`; thresholds of the precision gate
(`snapshot-dirty-precision`).

Showcase: exempt (tests and benchmark tooling only).

## Acceptance

- `CaveRunScene` exposes the supported-seed list; the survival test fails with
  the seed number when a listed seed's character dies before the last measured
  tick (shown once by a temporary local edit, not committed).
- `NOIRPX_SLOW_TESTS=1 python3 scripts/run-unit-tests.py` passes
  `testDirtyChunkPrecisionSlowTier` on at least three cave_run seeds.
- `SimBenchmark --digest` for the default seed prints the same digest before
  and after.
- `## Result` lists each candidate seed with survived or died (tick, cause).
- PLAN.md no longer lists seed 999 as an unexplained exclusion: it is either
  supported or excluded with its cause.

## Result

Written at delivery.
