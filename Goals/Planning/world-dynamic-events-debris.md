---
id: world-dynamic-events-debris
title: Falling debris shower event
status: planning
priority: 51
track: noita
depends: [world-dynamic-events-scheduler]
blocked-by: []
areas: [sim-rules, sim-engine]
group: world-dynamic-events
---

## Why

`fallingDebrisShower` event type: rigid bodies spawn at ceiling of target region with downward velocity, fall, collide, despawn. Uses existing `RigidBodyCommand.spawn` and `advanceRigidBodies`.

## Scope

- Add `debrisShower` to `WorldEventKind`
- Kind handler in `WorldEventAdvance.swift`: spawn N rigid bodies (1×1 to 3×3, rock/sand material) at ceiling positions in region, random horizontal spread, downward velocity, lifetime 120 ticks
- Uses `Simulation.enqueueEntityCommand` with `RigidBodyCommand.spawn` for next tick
- Respects `maxRigidBodiesPerTick` (256) and `maxEntityCommandsPerTick` (256)

## Acceptance

- Event fires in fixture, rigid bodies appear in snapshot, fall, collide with floor, despawn
- Rigid body count ≤ budget
- Digest stable across runs
- Default tier green

## Result