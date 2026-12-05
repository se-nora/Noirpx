---
id: watchdog-load-robust-guard
title: Keep the full fire-over-oil watchdog in the slow tier and add a short default check
status: inprogress
priority: 5
complexity: 3
track: perf
depends: []
blocked-by: []
areas: [tests-infra]
---

## Why

`HeadlessWatchdogTests.testTenThousandTicksFireOverOilCompletes` asserts less
than 45 000 ms of thread CPU time in the default tier. On the M3 development
Mac all 16 runs of `docs/fire-oil-watchdog-baseline.md` printed more
(54-102 s), so `scripts/checks.sh` is red for every goal. The test also breaks
the PLAN.md development-loop budget: no default-tier test over 3 s in Release.
Contention does not explain the cost (same document), and its cause is the
subject of `fire-oil-watchdog-cost-cause`.

## Owner decision

Nora, 2026-12-05: "Combination of A and B, keep the full test in the slow tests
suite and add a fast test that is testing a more focused version of it", and
yes to shortening the default-tier run. This goal reads that as:

- Default tier: a short run with work checks, a per-tick CPU limit and a total
  CPU backstop. No 45 000 ms assertion.
- Slow tier (`NOIRPX_SLOW_TESTS=1`): the full 10 000-tick run, still asserting
  less than 45 000 ms, plus the same work checks and per-tick limit. It is
  expected to fail that time limit on this Mac. Neither `checks.sh --quick` nor
  `--full` sets the variable.
- "More focused" means shorter, on the same scene.

## What the scene does

Derived from reading `Simulation`, `FlameBehavior`, `FireBehavior` and
`LiquidMovementBehavior`; not run.

- The 1600 oil cells fall one cell on tick 1, before the fire may spread (from
  fire age 2). The fire never ignites the oil.
- All 50 fire cells expire at tick 32.
- The oil falls, spreads across the 512-cell-wide active region and keeps
  moving. It does not go idle.

So from tick 32 on there are exactly 1600 occupied cells, all oil. The test
comments that say the fire spreads through the oil and that ticks are idle
after burnout are wrong.

## Scope

Test-only, in `Tests/SimulationCoreTests/HeadlessWatchdogTests.swift`.

- One private helper in that file, used by both fire-over-oil tests: build the
  scene, advance N ticks with the current `activeChunks`, keep the maximum and
  total thread CPU time of ticks 2 to N, and at each checkpoint count occupied,
  oil and fire cells with `material(at:)` over the active region (x -256...255,
  y -192...127). Counting stays outside the timed samples.
- New default-tier test `testFireOverOilShortRunKeepsOilAndTickCost`: N = 100,
  checkpoints at ticks 50 and 100. Prints with the prefix `FireOverOilShort:`.
- `testTenThousandTicksFireOverOilCompletes` keeps its name, scene,
  `FireOverOil: <ms> ms` print and 45 000 ms assertion, and starts with
  `try skipUnlessSlowTier()`. Checkpoints at ticks 50 and 100 and every 1000th
  tick.
- Correct the comments to describe what the scene does.

Non-goals:

- No change to `Sources/`, `scripts/checks.sh`, `TestTier.swift`, or the dated
  log `docs/fire-oil-watchdog-baseline.md`.
- No change to `scripts/measure-fire-oil-watchdog.sh`. It stays a tool for the
  recorded historical commits: it unsets `NOIRPX_SLOW_TESTS` and rejects a
  commit whose watchdog test file differs from its base.
- No new scene in which the fire really burns oil, and no separate evaluator
  file or synthetic tests.
- The idle-cave test stays unchanged (`watchdog-idle-cave-default-tier`).
- No speed work on the simulation.

## Acceptance

- [ ] In Release, the default tier runs the 100-tick test in at most 3 s (xUnit
      time). At both checkpoints it asserts 1600 occupied cells, 1600 oil cells
      and 0 fire cells; every timed tick takes at most 250 ms CPU and ticks 2
      to 100 at most 3000 ms CPU in total. It has no 45 000 ms assertion.
- [ ] The test prints the three counts, the maximum tick CPU and the total CPU.
      Two isolated runs print the same counts, and `## Result` records all
      values.
- [ ] The 10 000-tick test is skipped without `NOIRPX_SLOW_TESTS=1`. With it,
      one run of `NOIRPX_SLOW_TESTS=1 swift test -c release --scratch-path
      .build --filter testTenThousandTicksFireOverOilCompletes` shows no failure
      other than possibly `< 45_000`. `## Result` records the printed ms and the
      maximum tick CPU. It is not rerun to get a green result.
- [ ] A temporary CPU spin (not a sleep, which thread CPU time does not count)
      that takes one timed tick over 250 ms makes the short test fail. A
      temporary extra oil cell does too. `## Result` records the commands and
      failure output; neither change is committed.
- [ ] `scripts/checks.sh <worktree> --quick` runs the short test and the
      idle-cave test and they pass. Any other failure is listed by name.
- [ ] If unchanged `Sources/` miss any of the three counts, show a tick over
      125 ms, or the short test exceeds 3 s, the pass stops and reports the
      numbers. It does not widen a bound.
- [ ] Apart from delivery files, the diff changes only
      `HeadlessWatchdogTests.swift`.
- [ ] `## Result` states that the default tier no longer guards total simulation
      speed over 10 000 ticks, and that the evidence is from one local Mac, not
      CI or iPhone.

## Result

Written at delivery: merge summary and unverified dimensions.
