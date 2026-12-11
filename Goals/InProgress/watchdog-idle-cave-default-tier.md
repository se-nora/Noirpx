---
id: watchdog-idle-cave-default-tier
title: Bring the idle-cave watchdog within the default-tier time budget
status: inprogress
priority: 25
complexity: 2
track: test
depends: [watchdog-load-robust-guard]
blocked-by: []
areas: [tests-infra]
---

## Why

PLAN.md limits a default-tier test to 3 s in Release, because the default
tier is the quick check agents run between edits.
`testTenThousandTicksIdleCaveCompletes`
(`Tests/SimulationCoreTests/HeadlessWatchdogTests.swift`) runs 10 000
whole-world ticks of a 256x128 idle cave in the default tier and takes about
8 s alone and over 60 s under load. The fire-over-oil watchdog in the same
file already has the intended shape: a 100-tick default-tier run with a
per-tick CPU bound, and the 10 000-tick run in the slow tier.

## Scope

Test-only, in `Tests/SimulationCoreTests/HeadlessWatchdogTests.swift`.

- A short default-tier idle-cave run with whole-world advance: N ticks chosen
  from measurement so the test stays under 3 s in Release, asserting the run
  is still playing, the tick count reached N, and a per-tick thread-CPU
  maximum that catches a runaway tick (same pattern and reasoning as the
  250 ms bound of `testFireOverOilShortRunKeepsOilAndTickCost`; the bound and
  its measured basis are stated next to it).
- The 10 000-tick run moves behind `skipUnlessSlowTier()` with its assertions
  unchanged.
- Both runs share one scene helper, as the fire-over-oil pair does.
- The code comment that names this goal id is replaced by a description of
  the tier split.
- PLAN.md and README are updated only where they list this test's tier.

`IdleCaveBenchTests.testIdleCavePerformance` is the neighbouring default-tier
test: it limits simulation to the viewport's active chunks and gates P95; the
watchdog covers whole-world advance and the worst single tick.

Non-goals: whether the 45 000 ms bound holds under load or on efficiency
cores (`fire-oil-watchdog-cost-cause`); engine changes.

Showcase: exempt (tests only).

## Acceptance

- `python3 scripts/run-unit-tests.py` passes, and `.build/noirpx-test-timings.tsv`
  shows every `HeadlessWatchdogTests` default-tier test under 3 s in Release.
- `NOIRPX_SLOW_TESTS=1 python3 scripts/run-unit-tests.py` executes the 10 000-tick
  idle-cave run; without the variable it is reported as skipped.
- The short run fails when its per-tick bound is set below the measured
  maximum locally (not committed).
- `grep -rn "watchdog-idle-cave-default-tier" Sources Tests scripts` returns
  nothing.

## Result

Split the idle-cave watchdog into a fast default-tier test (5,000 ticks, ~1.7 s) and a slow-tier test (10,000 ticks, gated behind `NOIRPX_SLOW_TESTS=1`), sharing a `runIdleCaveScene` helper following the fire-over-oil pattern from `watchdog-load-robust-guard`.

- Default-tier test `testFiveThousandTicksIdleCaveCompletes`: 5,000 ticks of whole-world `CaveRun` advance with checkpoints at 1000/2000/3000/4000/5000. Asserts exactly 5 checkpoints, `.playing` at each, `currentTick == advance + 1`, final tick 5001, max per-tick ≤ 2 ms, total ≤ 4 s (internal guard with CI margin; PLAN.md cap is 3 s). Measured locally: 1.703 s total, max per-tick 0.6 ms.
- Slow-tier test `testTenThousandTicksIdleCaveCompletes` moved behind `skipUnlessSlowTier()` with only the original 45 s total-CPU assertion unchanged.
- Shared helper `runIdleCaveScene` measures per-tick thread CPU via `clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)` and records `IdleCaveCheckpoint` metadata.
- Goal-id comment replaced with tier-split description. No goal-id references remain in Sources/Tests/scripts.
- No PLAN.md or README.md edits needed.

Verification:
- Default tier: 2 tests pass, 2 skipped, ~2 s total (both under 3 s PLAN.md cap).
- Slow tier (`NOIRPX_SLOW_TESTS=1`): all 4 tests pass.
- Full `checks.sh --quick` passes (warning gate, unit tests, showcase-videos self-test, replay gate, simcore-layout, edit-convention).

Unverified dimensions:
- Timing evidence is local (Mac M1 Release); CI variance on slower machines not measured. The 4 s internal guard provides margin over the 3 s PLAN.md cap.
