---
id: watchdog-idle-cave-default-tier
title: Bring the idle-cave watchdog within the default-tier time budget
status: planning
priority: 30
complexity: 2
track: perf
depends: [watchdog-load-robust-guard]
blocked-by: []
areas: [tests-infra]
---

## Why

`HeadlessWatchdogTests.testTenThousandTicksIdleCaveCompletes` runs 10 000 ticks
in the default tier. It took about 12 s CPU at 0.75.1 (not measured again),
while PLAN.md allows no default-tier test over 3 s in Release. Its 45 000 ms
assertion also failed in the 0.75.1 parallel-suite arm of
`docs/fire-oil-watchdog-baseline.md`.

## Scope

Test-only. Measure the test first, then split it the way
`watchdog-load-robust-guard` splits the fire-over-oil test: a short default-tier
run with its own work checks, and the full run in the slow tier. No `Sources/`
change.

## Acceptance

- The default-tier idle-cave watchdog takes at most 3 s in Release (xUnit time)
  and fails on a runaway tick.
- The full 10 000-tick run is skipped without `NOIRPX_SLOW_TESTS=1`.

## Result

Written at delivery: merge summary and unverified dimensions.
