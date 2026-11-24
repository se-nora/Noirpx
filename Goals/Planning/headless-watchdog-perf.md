---
id: headless-watchdog-perf
title: Fix SimulationCore headless watchdog tick performance (10k ticks exceed 30s budget)
status: planning
priority: 18
track: infra
depends: []
blocked-by: []
areas: [sim-engine]
---

## Why

The tooling digest (runlog source, 8+ occurrences across suite/test-case/suite-failed signatures) shows HeadlessWatchdogTests failing on integration-main:
- `testTenThousandTicksIdleCaveCompletes`: 10,000 ticks take ~105-108s, budget is < 30s.
- `testTenThousandTicksFireOverOilCompletes`: 10,000 ticks take ~106-155s, budget is < 30s.

These are game-repository simulation performance regressions (SimulationCore tick loop), not loop-machinery issues. Per process-improvement.md "Tooling review", game-repository test infrastructure failures are handled by filing a dev-loop goal; the process engineer never edits the game repository.

## Scope

SimulationCore tick-loop performance in the integration-main worktree. Reduce the cost of 10,000-tick headless runs so both watchdog tests complete within the 30s budget. Loop machinery (autoloop.sh, goalq.py, toolreview.py, prompts, agents) is unchanged.

## Acceptance

- `swift test --filter HeadlessWatchdogTests` passes on integration-main.
- 10,000 idle-cave ticks complete in < 30s; 10,000 fire-over-oil ticks complete in < 30s.
- Tooling digest no longer reports HeadlessWatchdogTests failures.