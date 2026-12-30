---
id: rigid-body-impact-damage
title: Fast rigid bodies hurt the player and creatures
status: todo
priority: 55
complexity: 6
epic: materials
depends: [draw-rigid-bodies, rigid-body-blast-impulse-scale]
blocked-by: []
areas: [entities, sim-rules, sim-engine, sandbox-scenarios, persistence-core]
runner: claude
refinement-costs: 3.31
refinement-costs-architect: 1.43
refinement-costs-manager: 1.88
---

## Why

PLAN.md pillars 1 and 3: creatures and the player share the same physical hazards.
A rigid body moves through the player and creatures without hurting them.
`Simulation.advanceRigidBodies` collides only with terrain cells; the only contact
with the player is that touching or kicking a body pushes the body
(`RigidBodyCommand.swift`). `world-dynamic-events-debris` will drop a shower of
rock bodies and lists player damage as a non-goal, so without this goal that
shower is harmless.

## Scope

- `advanceRigidBodies` fills a per-tick record (body id, mass, the box at the
  start and at every sub-step, speed after gravity and before friction or
  collision), cleared like `lastProjectilePaths`. The pass loses impact speed on
  collision, so it is taken before. Boxes are at most one cell apart, so nothing
  tunnels.
- Creatures are hit in `CreatureTick.advance` beside projectile hits. The player
  is hit against the cells she held before the tick and damaged through
  `damagePlayer`.
- A contact is a (body, target) pair and ends after a full tick without overlap.
  - Player: judged once, when the contact opens. A contact opened by her own move
    is judged at the body's speed then, so walking into a resting body and
    pushing it never hurts.
  - Creature: hurt on the first tick of the contact at or above the threshold, so
    a body kicked while already touching one still hurts it.
- Named constants, integer maths; speed is `max(|vx|, |vy|)` in Q8. One rule for
  every living body (owner, 2026-12-30: the damage system is consistent for
  everything alive, and creatures have no unfair disadvantage):

  | | Player and creature |
  |---|---|
  | Threshold | 512 (2 cells/tick) |
  | Damage | 3 HP per cell/tick x mass/256 |
  | Cap per contact | 30 HP |

- Damage is `.physical`, so each body's resistance and armour apply; creature
  damage uses `applyDamage` with source `.contact`.
- A new cause of death, `DamageCause.rigidBody` (`.physical`, named like the
  others, for example "flying rock"). `SaveRulesVersionGuardTests` requires a
  format version bump of both run formats for a new code, so older saved runs are
  rejected. Update the guard table and `docs/interfaces/save-format.md`. The
  cause stays out of `StreamedRun.damageCauses`.
- The rule applies to every body, so a `world-dynamic-events-debris` shower hurts
  without further work. If that goal has merged first, add a test that a shower
  hurts the player.

Out of scope: standing on bodies or being pushed by them
(`character-controller`), bodies hitting each other, new places that spawn
bodies, saving bodies, sounds, Streamed Run, boss damage, bodies in inactive
chunks, falling terrain pieces (`detached-terrain-spike`).

## Acceptance

- A body at or above the threshold hurts the player once per contact; after a
  full tick apart a new contact can hurt again.
- The same holds for a creature, including one already overlapping a resting body
  that is then kicked.
- A body below the threshold, a resting body, and a resting body the player walks
  into or pushes do no damage. Tests cover speeds 511 and 512.
- Damage follows the formula at the threshold, between it and the cap, and at the
  cap, for two masses.
- A 1x1 body at 16 cells per tick hits a target anywhere on its path, on both
  axes, and not one behind a wall that stops it.
- A creature killed by a body takes the normal death path: kill count, loot,
  remains, split children.
- A 3x3 body dropped onto the player hurts her; when she dies this way, the run
  summary names the cause.
- The same seed and inputs give the same per-tick digest on two runs and with 1,
  2 and 4 workers.
- A save made during a contact loads with no body and no contact and does not
  hurt again. The new cause round-trips; older format versions are rejected with
  the existing error.
- A showcase scenario shows a thrown body hurting a creature within its time box.
  Any fingerprint that moves is recorded and explained in `## Result`.
