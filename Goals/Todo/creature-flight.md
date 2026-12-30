---
id: creature-flight
title: Make flying creatures fly
status: todo
priority: 10
complexity: 6
epic: creatures
depends: []
blocked-by: []
areas: [entities, sim-rules, sandbox-scenarios]
runner: claude
refinement-costs: 3.93
refinement-costs-architect: 1.60
refinement-costs-manager: 1.75
refinement-costs-po: 0.58
---

## Why

emberwing, spitling, burstback, healmender and splitwing are flyers in name
only. `MovementStepperFactory` gives them the ground walker, so they cannot
leave the floor, cannot cross a pit, and die when the floor under them is dug or
burned away. A player is safe from them on any ledge they cannot walk to. This
serves PLAN.md's hostile caves pillar, and through digging and flooding its
reactive terrain pillar. `creature-knockouts-and-freezing` needs a flyer in
mid-air, so it depends on this goal; that is why the priority matches.

## Scope

A flyer stepper for `movementMode` `.flyer` in
`Sources/SimulationCore/Session/`, selected by `MovementStepperFactory`. This is
shared by Cave Run and the streamed world through `CreatureTick.advance`.

- Where it may be: anywhere its whole body fits inside the world with no
  blocking cell. Losing the floor does not kill it, and it reports `canStand`
  true in mid-air and in liquid. Terrain kills it only when a blocking cell is in
  its body. Hazard damage is unchanged.
- World edge: for flyers, cells outside the world extents read as wall (as
  `CreaturePathing` already does). The Cave Run border is one destroyable cell,
  and without this a flyer could leave through a hole. Other modes are unchanged.
- Chase: one cell per move toward its target's center (the player, or a creature
  it fights). It tries the diagonal step, then the axis with the larger gap, then
  the other axis, takes only steps that close the gap, and otherwise holds. It
  slides along walls and lips and does not route around them; hovering under a
  lip is accepted.
- Wander: drifts sideways, reverses at walls and liquid, ignores ledges. While a
  blocking cell is within 3 rows below, it also rises one row per move, which
  lifts a floor-spawned flyer off.
- Liquids and fire: its own moves never increase the number of liquid or fire
  cells in its body. A flooded or burning flyer stays alive and may move out. A
  fully submerged player is therefore safe from melee flyers.
- Idle, winding up, stunned or frozen: hovers in place.
  `creature-knockouts-and-freezing` later adds the drop for stunned and frozen.
- Splitting: when a flyer dies, each child goes to the first place straight down
  from its offset where it can stand, at most 32 cells below. With no such place
  it is not spawned, uses no id, pays no gold and counts no kill. Today's
  splitlings are ground walkers created with no footing check, so a splitwing
  killed in mid-air would leave two that die on the next tick yet count as kills.
  Splitting by ground parents is unchanged.
- No random draws, no new saved field, no save format change. Bump
  `SaveCodec.rulesVersion`.
- This goal owns the "body fits" check, the two-dimensional chase step and the
  extents-as-wall read. `slimeskimmer-swims` reuses them.
- Showcase: `emberwing-over-the-gap` in `Sources/SandboxScenarios/Scenarios/`
  and its `SandboxCatalog.all` line.
- Effects on open goals, no edit needed here: `creature-liquid-coupling` pushes
  only creatures that cannot stand, so it leaves flyers alone (its remark that
  flyers use the ground stepper goes stale). `overworld-surface-creatures` places
  flyers on the ground and needs no change.
- Expected to move: `testFactoryFallsBackToGroundWalkerForDeferredModes` (point
  it at `.climber`), flyer cases in the attack, shot-damage, motion, faction and
  ranged-creature tests, generated-world pins that contain flyers, and scenario
  fingerprints with flyers (the gallery, palette lineup and streamed ranged
  shot scenarios).
- Non-goals: pathfinder, spawn placement, nests, patrol, poses, healer AI,
  streamed eviction, swimmers, climbers, new species, attack or damage changes,
  burst aim (off-diagonal bursts already fire along one axis only), art.

## Acceptance

- [ ] A test removes the floor under each of the five flyer species, with no fire
      or acid reaching the body: all stay alive and in the world.
- [ ] A chasing emberwing crosses an open pit wider than itself and reaches
      contact with a target on the other side, once higher and once lower than
      its start. The same holds for a creature target.
- [ ] With a full wall between flyer and target it stays alive, never enters the
      wall, holds without oscillating, and an aimed-bolt flyer does not fire
      through it.
- [ ] No move of a flyer's own puts its body in a blocking cell, outside the
      world or in a chunk that is not resident, including through a hole in the
      Cave Run border.
- [ ] A chase never moves a dry flyer into liquid or fire. A flooded flyer
      survives water and can leave it; sand filling its body kills it.
- [ ] A wandering flyer spawned on a floor lifts off, and reverses at walls and
      at liquid.
- [ ] An idle, winding-up, stunned or frozen flyer over a pit keeps its position.
- [ ] A splitwing killed in mid-air above a floor leaves two splitlings alive on
      that floor. With no floor within 32 cells none spawns and no extra gold or
      kill is credited.
- [ ] From the air, one test per flyer attack mode: an emberwing bites, a
      spitling hits with its bolt, a burstback hits a player level with it or on
      an exact diagonal, a healmender heals an ally within 8 cells.
- [ ] Existing walker, hopper and burrower tests pass unmodified.
- [ ] Same-seed runs give equal digests on one and on several workers, and a
      save and load in mid-flight continues identically.
- [ ] The `emberwing-over-the-gap` showcase shows an emberwing crossing a pit to
      a player on a ledge within its time box, a test asserts it, and the MP4
      path is in the QA evidence.
- [ ] Moved pins and fingerprints are listed with the reason, and
      `docs/interfaces/creatures.md` states the flight rule.

## Result

Written at delivery.
