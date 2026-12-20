---
id: player-knockback
title: Explosions and creature contact push the player
status: planning
priority: 60
complexity: 4
track: noita
depends: []
blocked-by: []
areas: [character, sim-rules]
runner: claude
---

## Why

PLAN.md pillar 1 health/damage: the parent goal health-damage-system lists
knockback from explosions and creature contact as its first post-M4 slice.
`character-kick` (0.391.0) is merged, so the dependency is gone. A blast or bite
today costs HP and leaves the player's motion unchanged.

## Scope

- A deterministic integer impulse on the player from explosion damage events
  (direction from blast centre, magnitude falling off with distance) and from
  creature contact (away from the creature).
- Applied in the fixed tick through the character controller's velocity; no
  wall-clock input; save/restore carries any pending impulse.
- Out of scope: knockback on creatures, kick self-recoil, new damage, UI.

## Acceptance

- Tests: a blast left of the player moves it right and up within N ticks; a
  bite from the right moves it left; whether an immune (zero-damage) hit still
  pushes is decided in the goal and pinned by a named test.
- Deterministic replay: identical seeded sequence gives identical position
  timeline; save mid-impulse and restore continue identically.
- Showcase scenario showing a blast throwing the player, MP4 path in QA
  evidence; fingerprints recorded.
