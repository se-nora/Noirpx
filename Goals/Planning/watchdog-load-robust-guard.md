---
id: watchdog-load-robust-guard
title: Make the fire-over-oil watchdog a load- and machine-robust guard
status: planning
priority: 5
complexity: 4
track: perf
depends: []
blocked-by: []
areas: [tests-infra]
---

## Why

`HeadlessWatchdogTests.testTenThousandTicksFireOverOilCompletes` asserts less
than 45 000 ms of thread CPU time. On the M3 development Mac all 16 runs of
`docs/fire-oil-watchdog-baseline.md` printed more (54-102 s), so
`scripts/checks.sh` is red for every goal. That serves no PLAN.md pillar and
slows every delivery.

No slowdown of main (`7315cbea`) against 0.75.1 (`f70c3a99`) was found under
the noise rule. Isolated medians are 65652 ms (main) and 93621 ms (0.75.1,
HIGH SPREAD), against about 24 s recorded at the 0.75.1 delivery. The cause of
that gap is unmeasured. Contention is not it: loaded / unloaded was 0.98-1.08
and parallel / isolated 0.82-1.04.

## Open decision (owner: Nora)

No guard design turns the default tier green on this Mac while a default-tier
`< 45_000` ms assertion stays. Both questions below need an answer before this
goal moves to `Goals/Todo/`.

**Q1: what replaces the default-tier 45 000 ms assertion?**

- A (recommended): work invariants (fire burns out, occupied cells never exceed
  the cells placed), a 250 ms CPU limit per tick, and a 300 000 ms total CPU
  runaway backstop.
- B: the same new checks, with 45 000 ms kept only in the opt-in slow tier
  (`NOIRPX_SLOW_TESTS=1`), where it is red on this Mac.
- C: keep the assertion. The check stays red until simulation speed work lands,
  which may not be enough. The goal then waits behind that work.

**Q2: shorten the default-tier run?** The test takes about 65 s, and PLAN.md
allows no default-tier test over 3 s. Recommended: yes, a short run by default
and the full 10 000 ticks in the slow tier.

Why these numbers: 300 000 ms is about 3x the worst measured run (101.6 s) and
4.6x main's isolated median. 250 ms is at least 25x the worst measured average
tick (about 10 ms). The maximum single tick has not been measured.

## Draft design (option A)

Test-only. No `Sources/` or `scripts/checks.sh` change.

- A pure evaluator in `Tests/SimulationCoreTests/WatchdogGuard.swift` takes
  per-tick CPU samples, checkpoint cell counts and limits, and returns the
  violations. The thread CPU sampler moves there.
- `Tests/SimulationCoreTests/WatchdogGuardTests.swift` feeds it synthetic data.
- The fire-over-oil test in `HeadlessWatchdogTests.swift` counts fire and
  occupied cells with the existing `material(at:)` every 500 ticks and uses the
  evaluator.

Rejected: an in-process calibration ratio (the thread can change core type
between windows, it does not cancel a toolchain cause, and its limit is a new
budget anyway) and a serialized perf tier (isolated runs already exceed the
budget).

From reading the code, not measured: the oil may fall and keep acting after the
fire is gone, so the test's "idle after burnout" premise may be false. In that
scene the occupied-cell count bounds the per-tick work.

The idle-cave 10 000-tick test in the same file stays unchanged, so that this
decision does not loosen a second limit. It exceeded 45 s in the 0.75.1
parallel-suite run, which is a follow-up risk. `IdleCaveBenchTests` is out of
scope.

## Acceptance

These criteria assume Q1 = A.

- [ ] The fire-over-oil test no longer asserts `45_000`. It asserts the burnout
      tick, at most 1650 occupied cells at every checkpoint, at most 250 ms CPU
      per tick and at most 300 000 ms CPU in total. The idle-cave test is
      unchanged.
- [ ] Default-tier synthetic tests of the evaluator cover one passing case and
      one failure each for late burnout, excess cells, a slow tick and excess
      total. The real test uses the same evaluator.
- [ ] The test prints burnout tick, peak occupied cells, maximum tick CPU and
      total CPU. Two isolated runs give the same burnout tick and peak cells,
      and `## Result` records all four values.
- [ ] If unchanged main never burns out, exceeds 1650 cells, or has a tick over
      125 ms, the pass stops and reports. It does not widen a bound.
- [ ] A temporary, uncommitted slowdown of one tick beyond 250 ms makes the real
      test fail, and a temporary extra oil pour makes the cell bound fail.
      `## Result` records the commands and output.
- [ ] `scripts/checks.sh <worktree> --quick` runs the watchdog tests (not
      skipped) and they pass. Any other failure is listed by name. The slow test
      runs at most three times in the pass.
- [ ] The diff touches no `Sources/` file and not `scripts/checks.sh`.
- [ ] `## Result` states that this is not a speed-regression guard and that the
      evidence is from one local Mac, not CI or iPhone.

If Q2 is yes:

- [ ] The default-tier fire-over-oil run takes at most 3 s in Release (xUnit
      time) and keeps the cell-count and per-tick checks.
- [ ] The full 10 000-tick run is gated by `skipUnlessSlowTier()`, passes once
      with `NOIRPX_SLOW_TESTS=1` and shows as skipped without it.
- [ ] If burnout does not fit in the short run, only the slow tier asserts it,
      and `## Result` says so.

If Q2 is no, `## Result` and PLAN.md record this test as an exception to the 3 s
rule.

## Result

Written at delivery: merge summary and unverified dimensions.
