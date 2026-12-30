---
id: slimeskimmer-swims
title: Let the slimeskimmer swim
status: todo
priority: 48
complexity: 5
epic: creatures
depends: [creature-flight]
blocked-by: []
areas: [entities, sim-rules, sandbox-scenarios]
runner: claude
refinement-costs: 3.93
refinement-costs-architect: 1.60
refinement-costs-manager: 1.75
refinement-costs-po: 0.58
---

## Why

The slimeskimmer is the one swimmer, and it moves with the ground walker's
rules, so afloat it dies on its first tick. A pool is no threat of its own:
nothing hunts the player in it. A swimmer makes a pool a hostile place (PLAN.md
hostile caves and reactive terrain pillars). The species does not yet appear in
generated worlds, because its placement rule asks for a floor that is both slime
and blocking; `cave-run-creature-habitat-gaps` fixes that. Until it lands the
player sees swimming only in the showcase.

## Scope

A swimmer stepper for `movementMode` `.swimmer` (slimeskimmer, 3x2), selected by
`MovementStepperFactory`, reusing the "body fits" check, two-dimensional chase
step and extents-as-wall read from `creature-flight`.

- Swimmable liquids: water, oil, blood, slime and magic liquid
  (`PathTerrainClass.liquid`). Its own moves never enter lava, acid or fire
  unless it is already touching one. Damage is unchanged.
- Afloat means the body fits and at least 3 of its 6 cells are swimmable, so a
  one-row puddle holds it.
- Chase while afloat: the chase step, only to places where it is also afloat, so
  it never leaves the liquid by itself. A player on the bank can stand out of
  reach.
- Wander while afloat: drifts sideways, turns at the pool edge, and rises and
  sinks in a fixed cycle taken from `movementPhase` where the liquid allows.
- On a floor out of liquid it moves as a ground walker, and may also step off a
  bank where it would be afloat one row lower.
- Not afloat and with no blocking cell in the row under its body: it falls one
  cell per move, as `HopperStepper` does, instead of dying. This applies in idle,
  wander and chase (today movement runs only in wander, chase and fleeing, so an
  idle skimmer would hang over a drained pool). Stunned and frozen keep the
  existing rules. With partial support it rests and does not die.
- Terrain kills it only when a blocking cell is in its body. Once
  `creatures-fall-instead-of-dying` has landed, its rules replace this: a
  blocking cell alone does not kill, and landing costs what it costs the witch.
- It reports `canStand` true while afloat, so `creature-liquid-coupling`'s
  current does not push it.
- No random draws, no new saved field. Bump `SaveCodec.rulesVersion`.
- Correct the statements that swimmers move as ground walkers (the comment near
  `CreatureSpawn.swift` line 380 and
  `docs/interfaces/cave-world-and-cave-run.md`).
- Showcase: `slimeskimmer-pool` in `Sources/SandboxScenarios/Scenarios/` and its
  `SandboxCatalog.all` line.
- Tests and the showcase use built pool layouts, not generated pools.
- Non-goals: spawn rules and roster rows, pool generation, player swimming,
  breath, leaping at a player on the bank, flyers, climbers, new species.

## Acceptance

- [ ] A slimeskimmer in the middle of a deep pool stays alive, and while chasing
      moves up, down and sideways within it.
- [ ] It bites a player in the liquid above, below and beside it.
- [ ] It is afloat with 3 of 6 cells swimmable and not with 2. It swims in water,
      oil, blood, slime and magic liquid, and floats in a one-row puddle.
- [ ] No move of its own puts its body in a blocking cell, lava, acid or fire.
- [ ] With the player on the bank it swims to the near edge and stays in the
      pool, and it bites a player whose body it can overlap from there.
- [ ] A wandering skimmer stays in its pool and changes depth.
- [ ] Draining the pool leaves it alive on the floor, where it walks, including
      when it was idle.
- [ ] On a dry floor beside a pool it walks as before, and it enters the liquid
      when chasing a player in it.
- [ ] A floating skimmer beside a current is not pushed (`canStand` true).
- [ ] Other movement modes keep their tests unmodified; same-seed digests match
      across worker counts and across save and load.
- [ ] The `slimeskimmer-pool` showcase shows it chasing a player through a pool
      within its time box, a test asserts it, and the MP4 path is in the QA
      evidence.
- [ ] `docs/interfaces/creatures.md` states the swimming rule, and moved pins and
      fingerprints are listed with the reason.

## Result

Written at delivery.
