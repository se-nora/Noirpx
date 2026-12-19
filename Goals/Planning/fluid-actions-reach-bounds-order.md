---
id: fluid-actions-reach-bounds-order
title: Check bounds before reach in collectFluid and pourFluid
status: planning
priority: 60
complexity: 2
track: noita
depends: [character-dig]
blocked-by: []
areas: [character]
runner: claude
---

## Why

`CaveRun.dig(at:)` checks `Simulation.coordinateBounds` before `withinFlaskReach`, so extreme `Int` coordinates cannot trap in the reach arithmetic. `collectFluid` and `pourFluid` check reach first, so a target at `Int.min` can trap there.

## Scope

Reorder the guards in `collectFluid` and `pourFluid` (Sources/SimulationCore/Session/CaveRun.swift) to match `dig(at:)`, with a test per method that passes `Int.min`/`Int.max` coordinates and expects `false` without trapping. No behavior change for in-range targets.

## Acceptance

- `collectFluid` and `pourFluid` return `false` for `Int.min` and `Int.max` coordinates on both axes without trapping.
- All existing flask and fluid tests pass unmodified.
