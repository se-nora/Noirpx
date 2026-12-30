---
id: slimeskimmer-swims
title: Let the slimeskimmer swim
status: planning
priority: 48
complexity: 5
track: noita
depends: [cave-run-creature-habitat-gaps]
blocked-by: []
areas: [entities, sim-rules, sandbox-scenarios]
runner: claude
---

## Why

The slimeskimmer is the one swimmer, and it moves with the ground walker's rules.
A pool is no threat of its own: nothing hunts the player in it. Today the species
also never appears in generated worlds, which the dependency fixes.

## Scope

- A swimmer stepper for `movementMode` `.swimmer`: in liquid it needs no floor and
  moves in all directions, and it chases a player who is in or beside the pool.
- It does not die for being afloat.
- For refinement to settle, currently unknown: what it does out of liquid (the
  habitat goal places it on a floor beside slime), which liquids it accepts, and
  whether generated pools are deep enough for its 3x2 body. Measure the last one
  before writing acceptance numbers.
- `creature-liquid-coupling` pushes a creature that cannot stand in a liquid.
  State whether a swimmer resists the current.
- Bump `SaveCodec.rulesVersion`.
- Non-goals: spawn rules and roster rows, player swimming, breath, flyers,
  climbers, new species.

## Acceptance

- [ ] A slimeskimmer in the middle of a deep pool stays alive and moves up, down
      and sideways within it.
- [ ] It reaches a player swimming above, below and beside it.
- [ ] It never enters a blocking cell, and a chase alone never takes it out of
      the liquid into open air.
- [ ] Draining the pool leaves it in the state the refinement chose, with a test
      for that state.
- [ ] Other movement modes behave as before; same-seed digests match across
      worker counts and across save and load.
- [ ] The `slimeskimmer-pool` showcase shows it chasing a player through a pool
      within its time box, a test asserts it, and the MP4 path is in the QA
      evidence.
- [ ] `docs/interfaces/creatures.md` states the swimming rule.

## Result

Written at delivery.
