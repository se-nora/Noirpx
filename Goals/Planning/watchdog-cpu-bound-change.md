---
id: watchdog-cpu-bound-change
title: Bound the 10 000-tick fire-over-oil watchdog in instructions retired instead of CPU time
status: planning
priority: 12
complexity: 3
track: test
depends: [fire-oil-watchdog-cost-cause]
blocked-by: []
areas: [tests-infra]
runner: claude
---

## Why

`testTenThousandTicksFireOverOilCompletes` bounds thread CPU time at 45 000 ms.
Thread CPU time depends on core placement and clock rate
([docs/fire-oil-watchdog-baseline.md](../../docs/fire-oil-watchdog-baseline.md)):
for the same work it measures 20 392 ms at default priority, 26 093 ms inside a
parallel full-suite run and 52 954 ms at background priority, where the bound
fails without a code defect (one run each). Instructions retired agree within
0.2 % across those three runs (about 321 000 million; idle cave about
56 600 million, within 0.24 %).

## Scope

Test-only, in `Tests/SimulationCoreTests/HeadlessWatchdogTests.swift`.

- Recommendation: replace the 45 000 ms assertion of the 10 000-tick
  fire-over-oil run with a bound on instructions retired by the timed ticks
  (`proc_pid_rusage`, `ri_instructions`), and print CPU time and P-core share
  without asserting on them. Keep the work checks (occupied, oil and fire counts
  at every checkpoint) and the printed maximum tick time; the 100-tick test
  keeps its 250 ms per-tick limit.
- Set the bound from the measured count with stated headroom (the present bound
  is about 2.2 x the default-priority CPU time, so about 2 x the count is the
  like-for-like starting point). Record the count, toolchain and build
  configuration (release) next to it, and apply the instruction bound only in
  the configuration it was calibrated in: a compiler or engine change moves it,
  and debug counts differ widely.
- The counter (`proc_pid_rusage` `ri_instructions`) is process-wide: it includes
  the engine's own worker threads, which is correct for work, and any other test
  in the same process. The runner gives each XCTest batch its own process and
  runs its tests serially. Print process CPU over thread CPU next to the count,
  without asserting on it, so foreign work in the process is visible.
- Alternative if instruction counts prove unusable on a supported host: bound
  only ticks completed and work counters, which catches runaway work but not
  slower code. Pinning a scheduling class is not recommended on present
  evidence: whether a test can raise its class from inside a background process
  is not measured.

This goal as written bounds only the 10 000-tick fire-over-oil run (slow tier).
The idle-cave 10 000-tick run belongs to `watchdog-idle-cave-default-tier`, which
moves it into the slow tier with the 45 000 ms bound unchanged as written today.
Until then it is a default-tier test that every `checks.sh` mode runs: in release
under `--quick` and `--full`, in debug under `--ios`. The measured release runs
stay within that bound (3 417, 4 993 and 10 113 ms), but an earlier figure of
over 60 s under load is neither reproduced nor explained
(docs/fire-oil-watchdog-baseline.md, Earlier figures).

`watchdog-idle-cave-default-tier` is in Goals/Todo and does not depend on this
goal. Refining this goal includes deciding whether to add that dependency or to
cover the idle bound here. Recommendation: add the dependency, so that goal
applies the same instruction bound, set from the idle run's own count as above,
when it moves the run, and the file has one kind of bound. Refinement also
settles how the instruction bound is re-calibrated after compiler or engine
changes, and what happens on a host that reports no instruction counter.

Non-goals: engine optimisation; changing a tier; the streamed-descent
wall-clock budgets.

Showcase: exempt (tests only).

## Acceptance

- The 10 000-tick fire-over-oil run passes with `NOIRPX_SLOW_TESTS=1` both at
  default priority and under `taskpolicy -b`, and the printed instruction counts
  of the two runs are recorded.
- The bound fails when set below the measured count locally (not committed).
- The bound, its measured basis and the toolchain are stated next to the
  assertion.
- No file under `Sources/` changes.

## Result

Written at delivery.
