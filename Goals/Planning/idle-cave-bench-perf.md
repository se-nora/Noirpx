---
id: idle-cave-bench-perf
title: Fix IdleCaveBenchTests p95 tick performance (exceeds 8ms budget)
status: planning
priority: 19
track: infra
depends: []
blocked-by: []
areas: [sim-engine]
---

## Why

The tooling digest (runlog source, 4 occurrences) shows IdleCaveBenchTests.testIdleCavePerformance failing on integration-main: p95 tick is 19834, budget is 8000 (<= 8ms). This is a game-repository simulation performance regression, not loop machinery.

## Scope

SimulationCore idle-cave tick performance in the integration-main worktree. Loop machinery unchanged.

## Acceptance

- `swift test --filter IdleCaveBenchTests` passes on integration-main.
- p95 tick <= 8ms for idle cave.
- Tooling digest no longer reports IdleCaveBenchTests failures.