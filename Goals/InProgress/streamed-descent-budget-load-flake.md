---
id: streamed-descent-budget-load-flake
title: The streamed-descent P95 tick budgets hold on a busy machine
status: inprogress
priority: 8
complexity: 5
track: tooling
depends: []
blocked-by: []
areas: [tests-infra, streaming]
runner: claude
---

## Why

`StreamedWorldSlowTests.testFullDescentMeetsCeilingsAndTickBudget` and
`StreamedWorldPrioritySlowTests.testFullPriorityDescentPasses` both failed with
`["P95"]` in one delivery gate of `world-streaming-run-hud-map` (2026-12-12,
load average near 49), on a branch that changes nothing in `SimulationCore`.
P95 was 18138 us against the 8000 us budget
(`StreamingBenchmark.tickBudgetMicroseconds`,
`Sources/SimBenchmark/StreamingBenchmark.swift` line 20), with the first tenth
of the run at 58324 us and the last tenth at 1704 us: the slow samples sit at
the start, which points at contention, not at the code. The same code passed the
slow tier in an earlier gate run. A wall-clock budget that fails with machine
load costs a whole `--full` checks run (the slow tier runs there); a budget
that holds under load keeps the streamed-world performance pillar enforceable.

## Scope

- Files: `Sources/SimBenchmark/StreamingBenchmark.swift` and
  `StreamingPriorityBenchmark.swift` (the `P95` failure at lines 150 and 100,
  and `GENERATION_P95`, which is the same kind of wall-clock budget, line 151),
  the two slow tests, `Tests/SimulationCoreTests/StreamingBenchmarkTests.swift`
  and `StreamingPriorityBenchmarkTests.swift`.
- Step 1, reproduce: a documented load (for example `taskpolicy -b` for the test
  plus one CPU-saturating process per core) under which the two tests fail with
  `P95` today; record the printed `STREAMING_LOAD` line and the tenth-of-run
  P95s.
- Step 2, choose by evidence which mechanism makes the verdict load-independent
  while a real tick-cost regression still fails: per-tick work measured in
  instructions retired or thread CPU time instead of wall time (see
  `watchdog-cpu-bound-change` for the counter and its limits), or the best of
  several attempts (a budget failure repeats the descent up to N times and
  passes only if one attempt meets it, so a real regression fails every
  attempt). State why the winner wins; keep the 8 ms budget as the stated
  product figure for the reference host and do not loosen it silently.
- Keep the existing reporting lines (`STREAMING_TICKS`, `STREAMING_DESCENT`,
  `STREAMING_LOAD`) so a failing run still shows the load it ran under.
- Non-goals: changing the world, the streaming algorithm or the budgets' values;
  the fire-over-oil watchdog.

## Acceptance

1. The failure is reproduced on demand under the documented load (command and
   outcome in `## Result`).
2. With that load in place both tests pass, and a deliberate tick-cost
   regression (a local, uncommitted busy loop of about 10 ms inside the timed
   tick) still fails both of them.
3. At default priority and no load both tests pass and the printed P95 is
   within the same range as before the change.
4. `swift test` unit tests of the benchmark types
   (`StreamingBenchmarkTests`, `StreamingPriorityBenchmarkTests`) pass.

## Result

Written at delivery.
