---
id: rigid-body-buoyancy
title: Rigid bodies float, sink, and displace in liquids and gases
status: todo
priority: 55
complexity: 7
epic: materials
depends: [material-liquid-roster, rigid-body-blast-impulse-scale]
blocked-by: []
areas: [entities, sim-rules]
runner: claude
---

## Why

Rigid bodies merged (0.94.1) but interact only with gravity and solids; floating, displacement by liquids, and gas lift are what make debris feel alive in a liquid world (pillar 1+3). Bodies need density-relative buoyancy so light bodies float on liquids and heavy bodies sink, plus gas lift in rising steam columns.

## Scope

In `advanceRigidBodies` (Simulation.swift), each tick sample the cells overlapped by the body's AABB and apply:
- Buoyancy force ∝ displaced liquid volume × liquid density, opposing gravity when body density < liquid density.
- Drag in liquids and gases damping per-axis velocity proportional to fluid density.
- Rest-on-liquid-surface: when body density permits, the body settles at the liquid surface instead of sinking through.
- Gas lift: body in a steam/gas column gains upward displacement.

All math Q8 FixedPoint, deterministic, tick-indexed, no RNG consumption in the rigid-body hot path.
Out of scope: body deformation, fluid pressure coupling to liquid-pressure-squirt, angular/rotational buoyancy (angle/angularVelocity stay stored-but-not-integrated).

## Acceptance

- BuoyancyTests: wooden-class body (body density < water density) dropped into a water pool floats with ≥50% of AABB above surface after 30 ticks; dense body (body density > water density) sinks to bottom after 30 ticks; both asserted with exact cell positions in a replay test.
- GasLiftTest: body in a rising steam column gains upward displacement; digest identical across two runs.
- RigidBodyTests regression suite green (`swift test --parallel` default tier).
- Buoyancy adds no RNG draw in `advanceRigidBodies`; snapshot digest unchanged for bodies in empty cells.

## Evidence Required

New `BuoyancyTests` with positions/digests; `swift test --parallel` default tier result.
