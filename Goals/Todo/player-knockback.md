---
id: player-knockback
title: Explosions and creature bites push the player
status: todo
priority: 60
complexity: 6
epic: player
depends: [streamed-run-harm-rules]
blocked-by: []
areas: [character, sim-rules, streaming, persistence-core]
runner: claude
refinement-costs: 6.78
refinement-costs-architect: 2.04
refinement-costs-manager: 3.75
refinement-costs-po: 0.99
---

## Why

PLAN.md pillar 1 (health and damage): `health-damage-system` lists knockback from explosions and creature contact as
its first post-M4 slice. A blast or bite today costs hit points and leaves the player's motion unchanged, and the
character has no horizontal velocity to push. `ragdoll-wand-detach` waits for this.

## Scope

Velocity and movement:

- The character gains a saved, integer horizontal knockback velocity (quarter-cells per tick, at most 12, with its
  sub-cell remainder). The vertical part of a push adds to `verticalVelocity` within its existing limit.
- One impulse entry point on the character, usable later by spell recoil. It does not fake a landing or a fall.
- Walk input is unchanged and adds to the push, so walking against it shortens it but does not cancel it at once. The
  push decays toward zero, slowly in the air and quickly on the ground.
- Knockback moves cell by cell through the normal collision test: no tunnelling, no step-up, no impact damage. A wall
  or ceiling stops that component.
- With no push, movement is identical to today's.

Sources, in both `CaveRun` and `StreamedRun`, with the same function and constants:

- Every explosion damage event that reaches the body pushes away from the blast centre, whoever caused it (her own
  blasts too, so a blast jump works). Nearer and larger blasts push harder; a blast at or below the body centre lifts
  by at least half its strength. Radius 0 does not push. Each event pushes once. Both runs
  already pass every blast of the tick to the shared harm step (`streamed-run-harm-rules`); damage rules stay as they are.
- Every creature bite gives a small shove away from the biter (on a tie, the biter's facing), with a small lift.
- Pushes of one tick are summed and then clamped once, so event order does not matter. A push computed after this
  tick's movement acts on the next tick, so the pending velocity is saved.
- Starting strengths, to tune against the bounds below and the showcase: blast 4 at its edge rising with squared
  nearness to `min(12, 2 + 2 * radius)`; bite 5 sideways and 4 up; decay 1 per tick in the air, 3 on the ground.

Decided behaviour:

- Immunity perks block damage, not physics: an immune blast or bite still pushes, with no damage and no new stun.
- A stunned or frozen player still ignores input but the body still flies. Levitation otherwise works as today.
- Fall damage follows the normal rule with no special case.
- No push on the death tick, and no pending push carries across a level change, sanctuary or restart.

Persistence and dependants:

- Both save formats carry the new state; bump the Cave run format and rules version and the streamed run format
  version, reject old saves as with other rule changes, and reject out-of-range velocity and remainder values on load
  (the Cave loader does not range-check vertical velocity or remainder today; add that).
- `WitchBody` must follow the faster body without snapping: its limit on cells moved across per tick assumes walking
  and liquid drift only.
- No random numbers or floats; left and right pushes mirror exactly (watch signed division rounding).

Out of scope: pushes from creature shots and ranged boss attacks, falling ice, hazard or status ticks, debris and rigid
bodies; knockback on creatures; spell and kick recoil; new or changed damage or stun; exposing the push direction
(`ragdoll-wand-detach` does that); screen shake, audio, UI.

## Acceptance

Tests on flat open ground unless stated:

- A radius-4 blast centred at the left edge of the body moves the player at least 5 cells right and at least 2 cells up
  within 30 ticks; mirrored from the right gives the mirrored path.
- A nearer blast throws farther than a farther one of the same radius. The largest possible push ends within 120 ticks
  and 64 cells.
- A bite from the right moves the player left by 1 to 5 cells, and the push ends within 15 ticks.
- Named tests: an explosion-immune blast and a melee-immune bite still push and do no damage; hazard and status ticks,
  creature shots, a radius-0 blast and the death tick do not push.
- A stunned player is still thrown. Holding toward the source changes the path but does not remove the push on its
  first tick.
- A push into a wall stops flush against it and the body never enters a blocking cell, including across a chunk edge
  and at negative coordinates.
- A maximum push over flat ground deals no fall damage; a push off a ledge deeper than the safe fall height deals the
  normal amount.
- With no push, a recorded input sequence gives the same position timeline as before this goal.
- Two pushes in one tick give the same result in either order; the same creature blast gives the same push in `CaveRun`
  and `StreamedRun`.
- The same seed and inputs give the same character on every tick. Saving mid-push and restoring continues identically
  in both formats; old versions and out-of-range values are rejected.
- The largest push keeps `WitchBody` following without a pose reset.
- A new showcase scenario shows a blast throwing the player and a bite shoving her, both confirmed by a test inside its
  time box; scenario fingerprints are recorded and the MP4 path is in the QA evidence.
- `PLAN.md` and the affected pages under `docs/interfaces/` (character, save format, Cave run) state the behaviour.
