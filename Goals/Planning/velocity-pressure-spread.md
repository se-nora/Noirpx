---
id: velocity-pressure-spread
title: Velocity-based pressure spreading for powder piles
status: planning
priority: 6
track: sim-engine
depends: [material-velocity-pressure]
blocked-by: []
areas: [sim-engine]
---

## Why

`material-velocity-pressure` gave cells velocity but deferred pressure. Piles still
spread from a static count of cells above (`MovingBehavior.computePressure`), so a
fast impact and a gentle pour settle the same way.

## Scope

- Derive pressure from the velocity difference between a cell and the occupied cell
  below it, and share it with left and right neighbours.
- Displace powder sideways into free or displaceable cells above a threshold,
  replacing or combining with the static rule in `MaterialVelocityResolver.sandFallback`.
- Settle the thresholds, and whether impact velocity must survive landing (motion is
  currently cleared when a cell is blocked).
- Out of scope: liquid squirting (`liquid-pressure-squirt`), UI, renderer,
  `ResidentSimulation`, and typed material categories.

## Acceptance

- The base of a 100x100 sand block spreads wider when it lands at speed than when the
  same block is placed at rest.
- A test shows horizontal displacement caused by velocity difference, not column height.
- Identical seeds reproduce velocity and movement; any digest, rules or save change is
  versioned and documented.
- `CornerPileAvalancheTests`, `LiquidDensityTests` and `MaterialMovementTests` pass.
- The warmed Release `SimBenchmark --motion-10k` p95 stays at or below 8 ms.

## Result
