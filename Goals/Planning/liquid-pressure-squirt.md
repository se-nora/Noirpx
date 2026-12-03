---
id: liquid-pressure-squirt
title: Pressure-driven liquid squirting through openings
status: planning
priority: 7
track: sim-engine
depends: [material-velocity-pressure, velocity-pressure-spread]
blocked-by: []
areas: [sim-engine]
---

## Why

Deep water currently seeps out of an opening at walking pace. A Noita-like world needs
a tall column to shoot sideways when its wall is breached.

## Scope

- Accelerate liquid sideways when pressure is high and the target direction is free,
  building on the pressure from `velocity-pressure-spread`.
- Motion storage is vertical only (`velocityYQ8`, `travelRemainderQ8`); decide how
  horizontal velocity is stored, capped, saved and hashed.
- Let connected columns equalize through a U-tube.
- Out of scope: powder spreading, UI, renderer, and `ResidentSimulation`.

## Acceptance

- A tall water column with a small hole opened at its bottom squirts sideways at high
  velocity; a short column squirts measurably less far.
- Water poured into one side of a deep U-tube rises on the other side toward an equal level.
- Water mass is conserved in both scenarios.
- Identical seeds reproduce velocity and movement; any digest, rules or save change is
  versioned and documented, with malformed-state rejection tests.
- Existing liquid suites pass and `SimBenchmark --motion-10k` p95 stays at or below 8 ms.

## Result
