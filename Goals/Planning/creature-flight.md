---
id: creature-flight
title: Make flying creatures fly
status: planning
priority: 10
complexity: 6
track: noita
depends: []
blocked-by: []
areas: [entities, sim-rules, sandbox-scenarios]
runner: claude
---

## Why

emberwing, spitling, burstback, healmender and splitwing are flyers in name only.
`MovementStepperFactory` gives them the ground walker, so they cannot leave the
floor, cannot cross a pit, and die when the floor under them is dug or burned
away. A player is safe from them on any ledge they cannot walk to.
`creature-knockouts-and-freezing` needs a flyer in mid-air, so it depends on this
goal; that is why the priority matches.

## Scope

- A flyer stepper for `movementMode` `.flyer`: it can occupy any open place for
  its body, without a floor, and moves in two dimensions.
- It wanders in the air and, when chasing, closes on the player both sideways and
  up or down. It never enters blocking cells.
- Losing the floor does not kill a flyer.
- Deterministic on every worker count and across save and load. Bump
  `SaveCodec.rulesVersion`.
- For refinement to settle, currently unknown: hover height and drift, how a
  flyer gets around a wall between it and the player, what it does in liquids,
  what a stunned flyer does until the knockouts goal lands, and whether spawn
  placement changes.
- Effects on open goals: `creature-liquid-coupling` pushes a creature that cannot
  stand, so a flyer must not count as unable to stand just for being in air.
  `creature-knockouts-and-freezing` depends on this goal and implements the drop
  of a stunned or frozen flyer. `overworld-surface-creatures` places flyers on
  the ground and needs no change.
- Non-goals: swimmers, climbers, changes to the pathfinder, new species, attack
  or damage changes, art.

## Acceptance

- [ ] A test removes the floor under each of the five flyer species: all stay
      alive and in the world.
- [ ] A chasing flyer crosses an open pit wider than itself and reaches a player
      on the other side, higher and lower than its start.
- [ ] No tick leaves a flyer's body overlapping a blocking cell, leaving the
      bounds or entering a chunk that is not resident.
- [ ] Ground walkers, hoppers and burrowers behave as before.
- [ ] Same-seed runs give equal digests on one and on several workers, and a
      save and load in mid-flight continues identically.
- [ ] Attacks that need line of sight or range still work from the air, one test
      per flyer attack mode (melee, aimed bolt, burst, ally heal).
- [ ] The `emberwing-over-the-gap` showcase shows an emberwing crossing a pit to
      a player on a ledge within its time box, a test asserts it, and the MP4
      path is in the QA evidence.
- [ ] Moved pins and fingerprints are listed with the reason, and
      `docs/interfaces/creatures.md` states the flight rule.

## Result

Written at delivery.
