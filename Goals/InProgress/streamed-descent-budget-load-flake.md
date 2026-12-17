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

The P95 tick verdict of both streamed-descent benchmarks is now the P95 of
instructions retired by the whole process per tick (`proc_pid_rusage`,
`RUSAGE_INFO_V6`), bounded by 8000 us x `referenceInstructionsPerCPUMicrosecond`
(9_900, the lowest of six release calibration rates, rounded down; bound 79.2M
instructions), asserted in release only. A counter that errors, reads zero or
goes backwards fails with `INSTRUCTIONS_UNAVAILABLE` (no wall fallback). The
reason token stays `P95`; wall figures are printed for information
(`STREAMING_TICK_WORK` / `STREAMING_PRIORITY_TICK_WORK` follow each TICKS line;
the priority output goes from 12 to 13 lines). Why this mechanism: a spinner load
inflates wall time 4 to 10x while the instruction P95 moved +0.6% to +1.4%, and a
retry-best-of-N would multiply the slow tier's run time. `GENERATION_P95` stays
wall-clock; it did not fail in any loaded run.

Evidence (commands and logs in the worktree's `.goal/`, pruned with it):
1. Reproduced with the unmodified binary under 48 CPU-spinner processes (6 per
   CPU, default priority, `.goal/loaded-run.py`, rung R1; `taskpolicy -b` was not
   needed): `--streaming` `P95_TICK_US=25316`, first tenth 17574, last tenth
   39603, `STREAMING_LOAD LOADAVG_1M=100.39`, `FAIL REASONS=P95`; priority ON
   17048 and OFF 39646, both `FAIL REASONS=P95`.
2. Under the same load (run A) both slow tests passed (streaming slow test wall
   P95 10097 us, instruction P95 8.15M against 79.2M). A local busy loop of about
   10 ms of reference work per tick (run B, reverted, none left in the diff)
   failed both slow tests with `REASONS=P95` (reference 10490 us and 19034 us),
   and all three CLI configurations.
3. Unloaded CLI after the change: streaming PASS (wall P95 778 us), priority ON
   PASS (1359 us), OFF PASS (1401 us); instruction P95 about 8.0M and 15M, 5 to
   10x under the bound.
4. Fast suites (StreamingBenchmarkTests, StreamingPriorityBenchmarkTests,
   StreamingGrowthTests): 33 passed in release and in debug; the tester's
   `NOIRPX_WARNING_GATE=1 scripts/checks.sh --quick` had 0 new warnings and one
   failure outside this goal (`ScenarioCaptureTests` watchdog test, timing under
   load, passes alone); the implementer's `--quick` run passed (3378). The
   delivery gate reruns all checks.

QA skipped: tooling/tests-only change, no qa area or path in the diff
(`goalq visual-required`: not required). Showcase scenario: none, benchmark
tooling change is exempt.

Unverified dimensions:
- The priority slow test was never seen passing under load inside XCTest (its
  wall P95 stayed under 8000 us because the load started late); the loaded CLI
  run of the same code stands in for it.
- Neither slow test was seen passing unloaded at default priority; that rests on
  the merge gate's slow tier. No run was truly idle (load average 26 to 35), so
  wall P95 against the earlier figures is unobserved (seen: streaming 778 to 997
  us, priority ON 1.4 to 1.5 ms).
- The instruction rate per CPU microsecond varied from 9281 to 24304 between
  runs; at the fast end the bound is about 3.3 ms of CPU, stricter, not looser.
  The constant needs recalibrating on a new host or toolchain. Host details
  (`sysctl`) were not collected.
- Instructions of priority pregeneration threads count toward the tick they run
  in; PREGEN=ON max can exceed the bound, P95 (about 15M) does not.
- No iPhone or device figures.

Follow-ups for planning: name the host in the constant's doc comment; add
unavailable-counter cases for `end()` without `begin()` and CPU time going
backwards; decide on pregeneration-thread crediting; judge `GENERATION_P95` in
instructions if it ever trips a gate.
