---
id: creature-liquid-coupling
title: Let currents carry hopping creatures
status: todo
priority: 55
complexity: 4
epic: creatures
depends: [liquid-flow-subchunk-resolution]
blocked-by: []
areas: [entities, sim-rules]
runner: claude
refinement-costs: 1.83
refinement-costs-general-purpose: 1.35
refinement-costs-manager: 0.48
---

## Why

A current carries the player but not a creature in the same water. Both should
obey the same world (PLAN.md pillar 1, living material world).

## Scope

Rule:
- Each tick, after its own move, a living creature is pushed when its
  `movementStepper` says it cannot stand at its position (`canStand` is false)
  and its `center` cell holds a liquid.
- Today only hoppers (`bounder`, `skitter`) are ever in that state. Ground
  walkers die without support today (with `creatures-fall-instead-of-dying` they
  fall, and are then in that state too), and `flyer`, `swimmer` and `climber`
  still use the ground stepper. There is no species list, so a real flyer or swimmer joins when
  it gets its own stepper.
- `movementMode` `.burrower` is excluded by name. Its `canStand` is always false,
  and a worm digs its own way through the ground.
- The drag is the player's: a quarter of `liquidVelocity(at:)`, at most one cell
  per tick.
- Sideways only. The hop arc is a fixed table of offsets without a collision
  check, so a vertical push could end a hop inside the floor.
- Whole cells come from the tick number, so no remainder is stored:
  `floor((tick + 1) * |drag| / 256) - floor(tick * |drag| / 256)`, with the sign
  of the drag, in Q8 cells.
- The push happens only if every cell of the moved body is inside the bounds and
  free of `blocksCharacter`. A chunk that is not resident reads as a wall.
- It also applies while the creature is stunned or frozen, which stops only its
  own movement. It uses no RNG and writes neither `velocity`, `direction` nor
  `movementPhase`.

Code:
- Move `liquidDragQ8` and its two constants from `FixtureCharacter` to a new
  `LiquidDrag` type in `Sources/SimulationCore/Entities/`, used by both. The
  player's movement does not change.
- The push is in `CreatureTick.advance`, right after `creature.advance`, so Cave
  Run and the streamed run share it. It reads the flow of the material tick that
  just ran. Add the query to `Simulation` if there is none, sharing the lookup
  with `SimulationSnapshot.liquidVelocity(at:)`.
- No saved field and no format change. Bump `SaveCodec.rulesVersion`.

Showcase: a new scenario with a hopper beside a drain. The current carries it
farther than its own hops do.

Out of scope: buoyancy or swimming for creatures, dead or knocked-out bodies,
pushing grounded creatures, and smoothing the drawn one-cell step.

## Acceptance

- [ ] A hopper in mid-hop with its centre in flowing water moves with the flow, to
      the left and to the right. The same hopper in still water, in air and on the
      ground does not.
- [ ] A ground walker and a burrower in the same flow are never pushed.
- [ ] A drag of 64 Q8 moves the creature 1 cell in every 4 ticks, a drag of 256 Q8
      1 cell in every tick, starting from any tick.
- [ ] The push never moves a body into a blocking cell, out of the bounds or into
      a chunk that is not resident.
- [ ] A stunned hopper in mid-hop is pushed.
- [ ] The existing `CharacterLiquidCouplingTests` pass with only the helper's name
      changed.
- [ ] Saved and loaded in mid-push, Cave Run and a streamed run continue with
      identical digests. Replays agree at every worker count.
- [ ] The showcase test compares the hopper with the same layout without water
      and proves the difference inside the time box.
- [ ] `rulesVersion` is bumped. Moved goldens and fingerprints are recorded again
      with the reason. `docs/interfaces/creatures.md` and
      `docs/interfaces/liquid-flow-velocity.md` state the rule and who is exempt.

## Result
