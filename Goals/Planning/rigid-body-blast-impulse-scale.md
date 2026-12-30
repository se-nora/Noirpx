---
id: rigid-body-blast-impulse-scale
title: Fix the blast impulse on rigid bodies
status: planning
priority: 45
track: noita
depends: []
blocked-by: []
areas: [sim-engine]
runner: claude
---

## Why

A blast throws a rigid body about 256 times faster than its own falloff formula
intends. In `Simulation.swift` the explosion code computes `magnitude` as
`power * 256 / distance` and multiplies it by `dx / denom`, where `dx` is
already Q8. A blast of power 285 five cells away gives about 14,600 cells per
tick, so the body reaches a wall within the same tick. Found by reading the
code while refining `draw-rigid-bodies`; not reproduced by running it.

## Scope

- Reproduce with a test, then give the impulse a playable scale.
- Settle whether a body only partly inside the blast square should be pushed.
  Today the whole body has to be inside.
- Related observation to decide here or split off: bodies have no friction, so
  one with sideways speed slides along the floor until a wall stops it.

## Acceptance

To be written at refinement.

## Result

Written at delivery.
