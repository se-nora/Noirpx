---
id: velocity-pressure-spread
title: Impact-velocity spreading for sand piles
status: todo
priority: 27
complexity: 8
track: sim-engine
depends: [material-velocity-pressure, material-horizontal-velocity]
blocked-by: []
areas: [sim-engine, sim-rules]
runner: claude
---

## Why

Pillar 1 (living material world). Sand falls with velocity, but that velocity is discarded
on landing: a fast dump and a gentle pour settle identically, because piles spread only
from the static count of cells above.

## Scope

- When falling sand is blocked by sand, derive impact pressure from the downward velocity
  difference (this cell minus the cell below) before motion is cleared. At or above a named
  threshold, convert it into outward horizontal velocity on sand, carried by
  `material-horizontal-velocity`. Very strong impacts may exceed terminal speed, up to the
  hard cap, and then slow through air drag.
- An impact may act through at most 8 contiguous sand cells in a row. It never moves a cell
  that already moved this tick. Below the threshold behaviour is unchanged.
- No new per-cell state beyond `material-horizontal-velocity`; bump `SaveCodec.rulesVersion`.
- Keep the static rule (`MovingBehavior.pressureThreshold`) as the resting behaviour.
- Files: `MaterialVelocityResolver.swift`, `Simulation.swift`,
  `docs/interfaces/core-grid-commands.md`, tests.
- Non-goals: liquids, other powders, explosions, `ResidentSimulation`, UI, renderer.

## Notes from the first attempt

Branch `agent/velocity-pressure-spread` (`82238ed7`, unreviewed, for reference only) moved
the landing grain to the free end of the run with no velocity. Dropped minus resting base
width, 20x20 block: threshold 512 gave 3, 4, 5, 6, 6 for seeds 1-5 and mean 4.3 for seeds
6-45 (21 of 40 reached 4). Threshold 256 was worse (-4, 1, 11, 5, 1), because a resting
block's own collapse reaches 256, and shorter reach was worse. Start from 512.

## Acceptance

- New test: a 20x20 sand block dropped 60 cells onto a flat floor settles wider at the base
  than the same block placed at rest: over seeds 1-40 the mean difference is at least 6
  cells and at least 32 seeds reach 4. Do not select seeds.
- New test: sand landing at terminal velocity on the centre of a supported 5-cell sand run
  with free ends gains outward horizontal velocity and ends farther out than the same cell
  landing below the threshold. (One supporting cell cannot show it: the diagonal fallback
  reaches the same place.)
- New test: the push never crosses solids, frozen chunks, or more than 8 cells.
- Sand count is conserved every tick in those tests.
- Two runs with the same seed produce equal snapshots every tick; a mid-impact save
  round-trips and continues identically.
- `CornerPileAvalancheTests`, `LiquidDensityTests`, `MaterialMovementTests` and
  `MaterialVelocity*` pass; changed goldens are explained.
- `SimBenchmark --motion-10k` and the sand avalanche scene: p95 at most 8 ms in Release,
  with machine load reported next to the numbers.

## Result
