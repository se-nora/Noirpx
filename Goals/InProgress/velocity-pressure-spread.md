---
id: velocity-pressure-spread
title: Impact-velocity spreading for sand piles
status: inprogress
priority: 6
track: sim-engine
depends: [material-velocity-pressure]
blocked-by: []
areas: [sim-engine, sim-rules]
---

## Why

Pillar 1 (living material world). Sand now falls with velocity, but that velocity is
discarded on landing: a fast dump and a gentle pour settle identically, because piles
spread only from the static count of cells above.

## Scope

- In `MaterialVelocityResolver`, when falling sand is blocked by an occupied cell, derive
  impact pressure from the downward velocity difference (this cell minus the cell below)
  before motion is cleared.
- At or above a named threshold constant (start at 256 Q8, one cell per tick), push sand
  sideways into a free or already-displaceable cell. If the immediate neighbour is sand,
  the push may travel through a bounded run of contiguous sand (at most 8 cells) and
  shift it outward; below the threshold behaviour is unchanged.
- Consume the impact in the landing tick. No new per-cell state, so no save-format or
  digest-layout change; bump `SaveCodec.rulesVersion` because rules change.
- Keep the static rule (`MovingBehavior.pressureThreshold`) as the resting behaviour.
- Files: `MaterialVelocityResolver.swift`, `Simulation.swift` only if the action needs more
  writes, `docs/interfaces/core-grid-commands.md`, tests.
- Non-goals: liquids, other powders (gold, gunpowder have no motion profile),
  `ResidentSimulation`, UI, renderer.

## Acceptance

- New test: the same 20x20 sand block on a flat floor, dropped from at least 60 cells,
  settles at least 4 cells wider at the base than when placed at rest, for seeds 1-5.
- New test: one sand cell landing at terminal velocity on a supported sand cell with a
  free side displaces sideways; the same cell landing below the threshold does not.
- New test: the sideways push never crosses solids, frozen chunks, or more than 8 cells.
- Sand count is conserved every tick in those tests.
- Two runs with the same seed produce equal snapshots every tick; a mid-impact save
  round-trips and continues identically.
- `CornerPileAvalancheTests`, `LiquidDensityTests`, `MaterialMovementTests` and
  `MaterialVelocity*` pass; changed goldens are explained.
- `SimBenchmark --motion-10k` and the sand avalanche scene: p95 at most 8 ms in Release,
  with machine load reported next to the numbers.

## Result
