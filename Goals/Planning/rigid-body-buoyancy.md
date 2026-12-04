---
id: rigid-body-buoyancy
title: Rigid bodies float, sink, and displace in liquids and gases
status: planning
priority: 55
track: noita
depends: [material-liquid-roster]
blocked-by: []
areas: [entities, sim-rules]
---

## Why

Rigid bodies merged (0.94.1) but interact only with gravity/solids; floating, displacement by liquids, and gas lift are what make debris feel alive in a liquid world (pillar 1+3).

## Scope

In the rigid-body integration, sample the cells overlapped by the body's AABB each tick: buoyancy force ∝ displaced liquid volume and liquid density; drag in liquids/gases; bodies rest on liquid surfaces when density permits. Deterministic, tick-indexed. Out of scope: body deformation, fluid pressure coupling to liquid-pressure-squirt.

## Acceptance

- Fixture: wooden-class body (low density) dropped into a water pool floats with ≥X% of AABB above surface after N ticks; dense body sinks to bottom — both asserted with exact positions in a replay test.
- Body in rising gas column gains upward displacement; digest identical across two runs.
- RigidBodyTests regression suite green.

## Evidence Required

New BuoyancyTests with positions/digests; `swift test --parallel` default tier result.