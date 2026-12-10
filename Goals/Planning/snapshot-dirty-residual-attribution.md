---
id: snapshot-dirty-residual-attribution
title: Attribute the remaining unchanged chunks published by incremental snapshots
status: planning
priority: 20
complexity: 5
track: perf
depends: [snapshot-dirty-precision]
blocked-by: []
areas: [sim-engine]
runner: claude
---

## Why

`snapshot-dirty-precision` publishes a chunk only when stored cell data
changed. `sand_avalanche` still publishes 0.3-2.1% of comparable dirty chunks
whose content matches the previous snapshot, and no per-path measurement says
why. Two candidates are read from the code and unmeasured: a held brush
repainting onto a moving cell, and a cell changed and changed back within one
tick.

## Scope

- Measure the unchanged published chunks per publish path.
- Add a test that rewrites non-zero heat through `set()`.
- Fix only what publication causes.
- Non-goals: wake rules, simulation behavior, the 10% gate.

## Acceptance

- PLAN.md records the unchanged published chunks of `sand_avalanche` seed 1001
  by cause, and the causes add up to the measured total.
- A test shows that writing a cell with the same non-zero heat through `set()`
  publishes nothing.
- `SimBenchmark --digest` prints the same `DIGEST=` lines as `main` at the
  branch point.
