---
id: watchdog-cpu-bound-change
title: Bound the 10 000-tick watchdog runs in instructions retired instead of CPU time
status: inprogress
priority: 12
complexity: 4
track: test
depends: []
blocked-by: []
areas: [tests-infra]
runner: claude
---

## Why

The slow-tier 10 000-tick runs `testTenThousandTicksFireOverOilCompletes` and
`testTenThousandTicksIdleCaveCompletes`
(`Tests/SimulationCoreTests/HeadlessWatchdogTests.swift` lines 239 and 193) bound
thread CPU time at 45 000 ms. Thread CPU time depends on core placement and
clock rate ([docs/fire-oil-watchdog-baseline.md](../../docs/fire-oil-watchdog-baseline.md)):
for the same fire-over-oil work it measures 20 392 ms at default priority,
26 093 ms inside a parallel full-suite run and 52 954 ms at background
priority, where the bound fails without a code defect (one run each).
Instructions retired agree within 0.2 % across those three runs (about
321 000 million; idle cave about 56 600 million, within 0.24 %). A gate that
fails with machine load costs a whole checks run (`--full` runs the slow tier);
a bound on work done keeps the watchdog meaningful (it catches slower code and
runaway ticks) and independent of load.

## Scope

Test-only, in `Tests/SimulationCoreTests/HeadlessWatchdogTests.swift` (and the
baseline doc's recorded bound).

- Replace the 45 000 ms assertion in both 10 000-tick slow-tier tests with a
  bound on instructions retired by the timed ticks (`proc_pid_rusage`,
  `ri_instructions`; `scripts/measure-fire-oil-watchdog.sh` line 297 shows the
  call). Take the count as a delta around the timed ticks only. Print thread CPU
  time, process CPU time over thread CPU time and the maximum tick time without
  asserting on them, so foreign work in the process is visible.
- Keep the work checks (occupied, oil and fire counts at every checkpoint;
  playing outcome and tick counts for the idle cave) and the 100-tick and
  5 000-tick default-tier tests with their per-tick limits unchanged.
- Bound = measured count x stated headroom (about 2 x, like-for-like with the
  present bound of about 2.2 x the default-priority CPU time), set from the
  count of this goal's own release run for each scene. Record the count,
  toolchain and build configuration next to each bound. The bound applies only
  in the configuration it was calibrated in (release): in debug the instruction
  assertion is skipped with a printed reason and the work checks stay.
- Re-calibration after a compiler or engine change: the assertion message names
  the printed count and the command that reprints it
  (`NOIRPX_SLOW_TESTS=1 python3 scripts/run-unit-tests.py -c release --filter HeadlessWatchdogTests`),
  and `docs/fire-oil-watchdog-baseline.md` states when to move the bound (a
  change that moves the count by more than the headroom needs a stated reason).
- A host whose counter reads zero or errors fails the test with an explicit
  message; there is no silent skip and no fallback to CPU time. The supported
  hosts are Apple-silicon Macs, where the counter exists.
- Pinning a scheduling class is out of scope: not measured to be possible from
  inside a background process.
- Non-goals: engine optimisation; changing a tier; the streamed-descent
  wall-clock budgets (`streamed-descent-budget-load-flake`).

Showcase: exempt (tests only).

## Acceptance

- Both 10 000-tick runs pass with `NOIRPX_SLOW_TESTS=1` at default priority and
  under `taskpolicy -b`; the printed instruction counts of the runs are
  recorded in `## Result`.
- Each bound fails when set below the measured count locally (not committed).
- Each bound, its measured basis and the toolchain are stated next to the
  assertion.
- No file under `Sources/` changes.

## Result

Written at delivery.
