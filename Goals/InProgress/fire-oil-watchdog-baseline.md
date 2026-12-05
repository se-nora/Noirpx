---
id: fire-oil-watchdog-baseline
title: Establish why the fire-over-oil watchdog is near its budget
status: inprogress
priority: 20
complexity: 5
track: perf
depends: []
blocked-by: []
areas: [sim-engine]
runner: claude
---

## Why

`HeadlessWatchdogTests.testTenThousandTicksFireOverOilCompletes` recorded about
24 s CPU at 0.75.1. On 2026-12-04 it took 41.6 s isolated (load about 10) and
51.3 s in the parallel suite (load 14-20) against a 45 s budget, and it can
block merges. Contention and a real slowdown are both unproven.

## Scope

Measure the test on current main and on 0.75.1, and on merges between them if
the gap is real. Out of scope: optimizing the tick; weakening or re-budgeting
the test before the cause is known.

## Acceptance

- [ ] Release CPU times for both commits, isolated and in the parallel suite, on
      one machine, with load averages recorded.
- [ ] The result names the first commit that slowed the test, or states that no
      slowdown was found at equal load.
- [ ] A fix goal is filed if main is slower; otherwise a proposal for a
      load-robust guard is filed.
- [ ] `goalq.py validate` passes.

## Result

Written at delivery: merge summary and unverified dimensions.
