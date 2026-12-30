---
id: shot-creatures-hunt-back
title: A creature the witch shoots comes after her
status: planning
priority: 38
complexity: 5
track: noita
depends: [creature-flee-when-hurt]
blocked-by: []
areas: [entities, creature-ai, persistence-core, sandbox-scenarios]
---

## Why

A creature notices her only within its `detectionRadius` or its territory
(`Creature.swift`, `noticesPlayer`), and being hit changes neither. Most radii
are 15 to 50 cells, the view's long edge is 509 cells and shots have no range
limit unless a blueprint sets one. A hit makes a neutral creature `provoked`
and sends pack mates to `.chase`, but the creature that was hit is left as it
was (`alertPackMates` skips the victim). She can stand off and kill it while it
wanders. PLAN.md pillar 3 (Hostile caves).

## Scope

- A living creature that takes damage from her shot or her blast (the same test
  that sets the player as `AlertSource.player`) hunts her: it is in `.chase`
  from the next tick and does not give up for distance for 600 ticks
  (10 seconds). Another such hit restarts the time.
- Pack mates that her hit alerts hunt for the same time.
- When the time is over, today's chase and give-up rules apply.
- Attacking is unchanged: ranged and caster kinds still need her within range
  and line of sight, and movement still refuses hazards.
- A creature hurt below its flee threshold keeps the rule from
  `creature-flee-when-hurt`; it does not hunt.
- Stationary turrets stay in place and do not hunt.
- Damage from materials, statuses or other creatures starts no hunt.
- Any new state is saved and in the digest, in both runs. Bump `rulesVersion`.
- Out of scope: searching at a last seen position, new paths or movement
  abilities, changed detection radii or damage, sounds and visual cues.

## Acceptance

- [ ] A test: a solitary idle creature, hit from beyond its detection radius on
      flat ground, is in `.chase` on the next tick and is closer to her 300
      ticks later.
- [ ] A test: with her kept beyond `loseInterestRadius`, it is still chasing
      just before the hunt time ends and has given up after the time plus the
      existing give-up delay; a second hit restarts the time.
- [ ] A test: a neutral creature hit from afar is provoked and hunts.
- [ ] A test: a ranged kind hunting from afar fires only once she is in range
      and in sight.
- [ ] Tests: a hurt fleeing creature, hazard damage and another creature's hit
      start no hunt.
- [ ] A save round trip in the middle of a hunt continues with an equal digest.
- [ ] A showcase scenario `shot-creature-hunts-back` shows a distant creature
      take a shot and close in, with a test that it happens within the time box.

## Result
