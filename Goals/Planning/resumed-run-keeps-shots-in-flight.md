---
id: resumed-run-keeps-shots-in-flight
title: Shots in the air survive a save and load
status: planning
priority: 70
epic: saves
depends: [resumed-run-keeps-creature-paths]
blocked-by: []
areas: [persistence-core, sim-rules]
runner: claude
---

## Why

PLAN.md: fixed ticks and seeded reproducibility. A save holds no projectile and no rigid body, in either run kind
(`docs/interfaces/save-format.md`). Saving and loading during a fight removes every shot, so an enemy shot about to hit
is gone, and the fight goes on differently. After `resumed-run-keeps-creature-paths` this is the largest remaining cause
of a resumed fight differing.

## Scope

- Decide whether projectiles and rigid bodies are saved or the documented rule stays. This is visible to the player:
  today loading a save escapes incoming shots.
- If they are saved: both run kinds, including which creatures a shot has already hit (`playerHitProjectileIds`, the
  boss's `hitProjectileIds`).

## Acceptance

- To be written at refinement.
