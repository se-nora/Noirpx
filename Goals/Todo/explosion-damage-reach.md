---
id: explosion-damage-reach
title: Explosions hurt only within their blast radius
status: todo
priority: 5
complexity: 5
track: noita
depends: []
blocked-by: []
areas: [sim-rules, entities]
runner: claude
---

## Why

Explosion damage ignores the blast radius. In `CaveRun` the player takes
`(power - d) x 30` HP at Chebyshev distance d (`CaveRun.swift`), so a standard
bomb (power 100, radius 3) kills a full-health player from about 96 cells, and a
painted blast (power 280 + radius) kills from 276 + radius cells: in a Cave Run
with creatures the Explosion brush kills the player wherever it is used.
Creatures take the full power only within 4 cells of the centre, so a creature
inside a radius-64 crater takes nothing. Explosions that hurt what they visibly
hit are part of `PLAN.md` pillar 1.

## Scope

- `ExplosionDamageEvent` carries the blast radius. Every producer (the queued
  explosions, painted blast, projectiles, gunpowder, creature explosions) fills
  it in.
- One named rule, `explosionDamageReach(radius:)` in `ExplosionConstants.swift`,
  is `max(radius, 4)` unless the pass measures a reason to differ and states
  it. The player and creatures take no explosion damage beyond it.
- Within the reach the damage amounts stay as they are: the player takes
  `(power - d) x 30`, a creature takes `power`. Immunity, damage protection and
  typed damage stay as they are.
- Update `PLAN.md` ("Brush work is transient input" and the explosion text),
  `docs/interfaces/cave-world-and-cave-run.md` and
  `docs/interfaces/materials-reactions.md` to state the new reach.
- If replay goldens change, re-record them with
  `scripts/regenerate-golden-digests.sh` and bump `SaveCodec.rulesVersion`. If
  none change, Result says so.
- Non-goals: the damage formula inside the reach, falloff curves, knockback,
  several explosions per tick (`explosion-damage-events`), blast shape or power
  (`explosion-power-tuning`), and the painted-blast power.

## Acceptance

- Unit test: a standard bomb leaves a full-health player 5 cells from its
  centre unharmed and still damages a player 2 cells away by the unchanged
  formula.
- Unit test: a painted blast at radius 1, 32 and 128 damages a player at
  distance `explosionDamageReach(radius:)` and not at that distance + 1, in a
  Cave Run with creatures.
- Unit test: a creature 40 cells from the centre of a radius-64 painted blast
  is damaged; a creature 5 cells from a radius-3 blast is not, as today.
- Existing creature explosion-damage tests pass unmodified. All radius-3
  explosions keep their 4-cell creature reach.
- `scripts/replay-gate.sh` and `scripts/phased-replay-gate.sh` pass; Result
  states whether any golden changed.
- Result holds a table of player lethal reach and damage reach in cells, before
  and after, for the standard bomb, the explosive spell and painted blasts at
  radius 1, 32 and 128.
- Showcase: a scenario, or an update to `explosion-brush-craters`, where a
  painted blast destroys a creature inside a large crater while a player
  outside the reach keeps full health, with a box test for both. The
  fingerprint is re-recorded and the merge report shows the change.
