---
id: rigid-body-blast-impulse-scale
title: Make blasts and kicks throw rigid bodies at a playable speed
status: todo
priority: 45
epic: materials
depends: [draw-rigid-bodies]
blocked-by: []
areas: [sim-engine, entities, sandbox-scenarios]
runner: claude
complexity: 6
refinement-costs: 7.89
refinement-costs-architect: 2.17
refinement-costs-manager: 5.26
refinement-costs-po: 0.46
---

## Why

Loose bodies should tumble away from a blast, slide and come to rest (PLAN.md
pillars: every cell reacts, and the player can read what happened). The code
cannot do that:

- The explosion impulse in `Simulation.swift` computes `magnitude` as
  `power * 256 / distance` and multiplies it by `dx / denom`, where `dx` is
  already Q8. A blast of power 285 five cells away gives about 14,600 cells per
  tick. There is no cap on the number of movement sub-steps.
- Fixing the units alone still gives 57 to 140 cells per tick.
- A resting body with restitution 0 and a sideways speed of at least 1 cell per
  tick moves 0 cells: the collision pass resolves only one axis, and the floor
  contact eats the sideways move. The existing kick (512 Q8) therefore does
  nothing to a resting body, and a falling body that drifts slowly into a wall
  hangs on it.
- Bodies have no friction, and at restitution 128 a resting body keeps bouncing
  by a fraction of a cell, so it never settles.

Found by reading the code; nothing was run or measured.

## Scope

All numbers below are tunable starting values, assumed at refinement. Record the
shipped ones here and in PLAN.md.

Blast impulse (end of `applyExplosion`, `Simulation.swift`):

- Speed in Q8 per tick is `blastFalloffPower(power, r2, d2) * 8`, where `d` is
  the distance to the nearest body cell. In cells per tick at centre and rim:
  creature shot (power 20, radius 3) 0.6 and 0.3, gunpowder 3.1 and 1.6, bomb
  4.4 and 2.2, painted blast of radius 6 8.9 and 4.5.
- A body is pushed when any of its cells lies in the disk of the blast radius
  around the impact cell (`input.center`), the same disk that hurts the player.
  This replaces the "whole body inside the square" rule. Walls do not shield a
  body: damage to the player and creatures ignores cover too, and the PLAN.md
  "walls give cover" rule is about terrain cells.
- Direction is from the middle of the blast cell to the body centre, scaled so
  the longer axis gets the full speed. Zero offset pushes straight up. Mass is
  ignored, as it is today.
- A creature shot is meant as a nudge: it slides a resting body about
  0.75 cells at the centre and 0.3 cells at the rim.

Body movement (`advanceRigidBodies`):

- After gravity, cap each velocity axis at 4096 Q8 (16 cells per tick).
- Each sub-step resolves X, then Y. A blocked axis stops flush against the
  blocking cell and rebounds by restitution; the other axis keeps moving.
- A floor rebound of 256 Q8 or less becomes 0.
- Floor contact removes 128 Q8 of `|vx|` per tick, applied after moving.

Cleanup and documents:

- Delete the second copy of the collision code in
  `Sources/SimulationCore/Entities/RigidBodyEntity.swift`, used only by its own
  tests, and move those tests onto `Simulation`. No open goal needed it at
  refinement; search again before deleting.
- Replace `testExplosionNearBodyChangesVelocity` in
  `Tests/SimulationCoreTests/SimulationRigidBodyTests.swift`, which never
  explodes anything.
- Correct `docs/interfaces/rigid-bodies.md` (collision model, explosion impulse;
  it claims a 16 cells per tick cap that does not exist), the rigid body impulse
  lines in `docs/interfaces/materials-reactions.md`, and the PLAN.md blast
  paragraph.
- Add a showcase scenario `rigid-body-blast` (one file in
  `Sources/SandboxScenarios/Scenarios/` and its `SandboxCatalog.all` line), using
  the body spawn action that `draw-rigid-bodies` delivers.

Non-goals: mass, rotation, body-to-body collision, buoyancy or drag, new sand
displacement rules, cover from walls, player damage from bodies, saving bodies,
spawning bodies in real runs, new kick or contact magnitudes. Bodies can pass
through terrain in inactive chunks; that stays and needs its own goal before
streamed runs get bodies.

## Acceptance

Tests use the shipped numbers if tuning changes them; the expected values below
follow from the starting values.

- [ ] Kick regression, fails on main: a body resting on a floor with restitution
      0 and given a sideways impulse of 512 Q8 (the kick strength) moves exactly
      5 cells in 4 ticks, with no wall, and then has `vx` 0. Restitution 128
      gives the same.
- [ ] Scale regression, fails on main: a painted blast of radius 6 at (0, 0)
      gives 1x1 bodies at x = +5 and x = -5 (y = 0) a `vx` of exactly +1496 and
      -1496 Q8 after that tick.
- [ ] A 3x3 body on an indestructible floor, hit by a power 140, radius 4 blast
      at its middle row 3 cells from its near edge, slides 10 to 13 cells and
      stops within 10 ticks.
- [ ] A creature shot (power 20, radius 3) slides a resting body sideways at
      least half a cell when its nearest cell is at distance 1, and at least a
      quarter cell at distance 3.
- [ ] For a power 140, radius 4 blast, an 8x1 body whose nearest cell is at
      distance 4 gets 560 Q8. A body whose nearest cell is at distance 5, and a
      1x1 body at offset (4, 4), get nothing.
- [ ] A blast centred on the body centre pushes it straight up with `vx` 0. A
      blast of power 0 changes nothing.
- [ ] A 2x2 body falling from (3, 20) with `vx` 100 Q8 beside a wall at x = 5
      reaches the floor, flush with the wall.
- [ ] A resting body keeps its exact position and velocity (0, 0) for 60 ticks
      at restitution 0, 128 and 255.
- [ ] After a long fall, or nine blasts in one tick, no body moves more than 16
      cells per axis in a tick and none passes through a 1-cell wall in active
      chunks.
- [ ] Blast and slide cases behave the same mirrored, at negative coordinates
      and across a chunk edge. Two runs with the same seed have equal digests on
      every tick.
- [ ] The sand displacement check in `SimulationResidencyTests` still passes.
- [ ] The collision copy in `RigidBodyEntity.swift` is gone and has no caller.
- [ ] The `rigid-body-blast` scenario shows a resting body that is only partly
      inside the blast being thrown, a near and a far body sliding different
      distances, and an out-of-reach body staying put. All are at rest, clear of
      the world edges, within the scenario's time box. A test checks this, and
      the QA evidence names the MP4 path.
- [ ] The `rigid-bodies` showcase from `draw-rigid-bodies` still passes its rest
      and throw test. Every scenario fingerprint on main is unchanged except
      `rigid-bodies.txt`, re-recorded only if it moved. `rulesVersion`,
      `digestVersion` and the save format are unchanged.
- [ ] `docs/interfaces/rigid-bodies.md`,
      `docs/interfaces/materials-reactions.md` and PLAN.md describe the shipped
      behaviour.

## Result

Written at delivery.
