---
id: explosion-damage-reach
title: Explosions hurt only within their blast radius
status: inprogress
priority: 5
complexity: 5
track: noita
depends: []
blocked-by: []
areas: [sim-rules, entities]
runner: claude
---

## Why

Explosion damage to creatures ignores the blast radius: a creature takes the
full power only within 4 cells of the centre, so a creature inside a radius-64
crater takes nothing. The player rule already follows the radius
(`min(45, 6 x radius)` HP when a body cell is inside the disk, `CaveRun`).
Explosions that hurt what they visibly hit are part of `PLAN.md` pillar 1.

## Scope

- One named rule, `explosionDamageReach(radius:)` in `ExplosionConstants.swift`,
  is `max(radius, 4)` unless the pass measures a reason to differ and states
  it. Creatures take no explosion damage beyond it. The blast radius is
  `ExplosionDamageEvent.radius`.
- Within the reach a creature takes `power`, as today. Immunity and typed
  damage stay as they are. The player's damage rule does not change.
- Update `PLAN.md` ("Brush work is transient input" and the explosion text),
  `docs/interfaces/cave-world-and-cave-run.md` and
  `docs/interfaces/materials-reactions.md` to state the new reach.
- If replay goldens change, re-record them with
  `scripts/regenerate-golden-digests.sh` and bump `SaveCodec.rulesVersion`. If
  none change, Result says so.
- Non-goals: the player's damage rule, the damage inside the reach, falloff
  curves, knockback, several explosions per tick for creatures
  (`explosion-damage-events`), blast shape or power (`explosion-power-tuning`),
  and the painted-blast power.

## Acceptance

- Unit test: a painted blast at radius 1, 32 and 128 damages a creature at
  distance `explosionDamageReach(radius:)` and not at that distance + 1.
- Unit test: a creature 40 cells from the centre of a radius-64 painted blast
  is damaged; a creature 5 cells from a radius-3 blast is not, as today.
- Existing creature explosion-damage tests pass unmodified. All radius-3
  explosions keep their 4-cell creature reach.
- `scripts/replay-gate.sh` and `scripts/phased-replay-gate.sh` pass; Result
  states whether any golden changed.
- Result holds a table of creature damage reach in cells, before and after, for
  the standard bomb, the explosive spell and painted blasts at radius 1, 32 and
  128.
- Showcase: a scenario, or an update to `explosion-brush-craters`, where a
  painted blast destroys a creature inside a large crater while a player
  outside the reach keeps full health, with a box test for both. The
  fingerprint is re-recorded and the merge report shows the change.

## Result

A blast damages a creature whose centre is within Chebyshev distance 4 of the
blast centre or inside the blast disk, so a large painted blast hurts what it
craters. Along an axis the reach is `explosionDamageReach(radius:)` =
`max(radius, 4)`. The player's damage rule is unchanged.

| Blast | Reach before | Reach after |
|---|---|---|
| Standard bomb (radius 3) | 4 | 4 |
| Explosive spell (`gunpowder_blast`, radius 3) | 4 | 4 |
| Painted, radius 1 | 4 | 4 |
| Painted, radius 32 | 4 | 32 |
| Painted, radius 128 | 4 | 128 |

No replay golden changed; `SaveCodec.rulesVersion` stays 22. Showcase scenario
`painted-blast-creature-reach`: the crawler dies in tick 31, the view settles at
tick 84 (free blood excluded, it keeps flowing), duration 90.

Unverified: iOS Simulator behavior, physical devices, and the frames of the
showcase video (the scenario was checked in headless captures of the macOS app
and by its box test).

Delivery checks: `checks.sh --full` passed once in full on the branch before
`main` took `audio-material-contact-phased` (2572 unit tests, 464 hosted tests,
both replay gates, headless smoke). The merge used `--checks quick`. After that
`main` change, the default and slow unit tiers passed (2555 XCTest passed, 3
skipped), but hosted tests, replay gates and headless smoke did not rerun: the
hosted build fails on the smoke build's leftover cache
(`checks-full-rerun-release-testability`). One run of
`StreamedWorldPrioritySlowTests` failed its P95 tick time at load average 53 and
passed on the next run.
