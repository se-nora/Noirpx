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

`CaveRunScene.supportedIncrementalSeeds` is `[42, 123, 999, 7]`. A default-tier
test fails with the seed number when a listed seed dies, and the slow-tier
precision gate runs `cave_run` on all four. No input-script, SimulationCore or
threshold change; no scenario (tests and benchmark tooling only).

Candidates, 1000 ticks at 256x128, scan schedule, unchanged script:

| Seed | Outcome | Tick, cause |
|------|---------|-------------|
| 999  | survived | |
| 42   | survived | |
| 123  | survived | |
| 7    | survived | |
| 2026 | died | tick 981 at (-47, -45), crawler contact |

Seed 2026 is not a generator contract breach (creature contact long after spawn,
away from the spawn area), so no follow-up goal was added for it.

Evidence: focused tests and `scripts/checks.sh --quick` passed (2412 passed, 38
skipped; slow gate passed over the four seeds); the default-seed `cave_run`
digest is `4be463a89c14f640` before and after. QA skipped: tests-infra only, no
app or rendering paths; code review APPROVE and tester PASS cover the criteria.

Follow-up: the acceptance text of `snapshot-dirty-precision` still names
`cave_run` seeds 42 and 123; the gate now runs the whole list.

Unverified:

- Seed 2026's death position and damage source rest on one temporary trace by
  the implementer, which was removed afterwards.
- Why seed 999, which used to die at tick 152, now survives was not established.
- Survival under the phased schedule was not measured.
- The survival test took 1.3 s alone and 2.4 s with 8 parallel jobs, against
  the 3 s default-tier limit.
- No app build or launch (no app sources changed).
- `SimBenchmark --digest` exits 1 at `cave_run_1024x512` tick 261 with and
  without this change (`bench-cave-run-1024-outcome`).
