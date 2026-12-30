---
id: rigid-body-impact-damage
title: Fast rigid bodies hurt the player and creatures
status: planning
priority: 55
complexity: 6
track: noita
depends: [draw-rigid-bodies, rigid-body-blast-impulse-scale, world-dynamic-events-debris]
blocked-by: []
areas: [entities, sim-rules]
runner: claude
---

## Why

PLAN.md pillars 1 and 3: creatures and the player share the same physical hazards.
A rigid body moves through the player and creatures without hurting them.
`Simulation.advanceRigidBodies` collides only with terrain cells; the only contact
with the player is that touching or kicking a body pushes the body
(`RigidBodyCommand.swift`).

`world-dynamic-events-debris` will be the first thing in a run to create bodies, a
shower of rock from the ceiling, and it lists player damage as a non-goal. Without
this goal that shower is harmless.

## Scope

- A body at or above a named speed that touches the player or a creature deals
  physical damage once per contact, scaled by speed and mass, with a cap. Slow and
  resting bodies are harmless.
- The speed is the one before the contact push changes it, so touching a body does
  not hide its impact.
- A body the player kicked or blasted can hurt creatures too.

Out of scope: standing on bodies or being pushed by them (an acceptance line of
`character-controller`), bodies hitting each other, new places that spawn bodies,
saving bodies, sounds, the Streamed Run.

## Acceptance

- A body above the threshold that hits the player or a creature lowers its health
  once. The same body does not hurt it again until the contact has ended.
- A resting body, or one below the threshold, does no damage.
- A fast body does not pass through a target between two ticks without hurting it.
- A creature killed this way takes the normal death path (drops, remains, kill
  count).
- When the player dies this way, the run summary names the cause.
- The debris shower can hurt a player who stands under it, on a fixed seed.
- The same seed and inputs give the same digest at different worker counts. If the
  contact memory has to be saved, a save during a contact continues identically.
- A showcase scenario shows a thrown body hitting a creature within its time box.
