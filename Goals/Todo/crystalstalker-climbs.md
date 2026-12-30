---
id: crystalstalker-climbs
title: Let the crystalstalker climb walls and ceilings
status: todo
priority: 44
complexity: 6
epic: creatures
depends: [creature-flight, creature-knockouts-and-freezing]
blocked-by: []
areas: [entities, sim-rules, sandbox-scenarios]
runner: claude
refinement-costs: 6.50
refinement-costs-architect: 2.12
refinement-costs-manager: 3.97
refinement-costs-po: 0.41
---

## Why

The crystalstalker is the only species with the movement mode `.climber`
(`Sources/SimulationCore/Session/CreatureSpecies.swift`), but
`MovementStepperFactory.swift` gives that mode the ground walker's rules. The
player sees a heavy beast that walks on floors and cannot follow her up a wall.
`docs/interfaces/creatures.md` records this as a fallback, and
`creature-mobility-archetypes` (0.70.0) deferred climbing to a later goal that
was never written. A hunter that comes along the ceiling makes height a weaker
refuge, and digging away what it clings to becomes a defence (PLAN.md pillar 4).

## Scope

A climber stepper for `movementMode` `.climber` (crystalstalker, 4x3, one move
per 9 ticks) in `Sources/SimulationCore/Session/`, returned by
`MovementStepperFactory`. It reuses the "body fits" check, two-dimensional chase
step and extents-as-wall read from `creature-flight`. Both runs use it.

- Body fits: none of its 12 cells blocks.
- Held: it fits and a cell that shares an edge with its body holds it. Below,
  any blocking cell holds, sand included. Beside or above, only a static blocking
  cell that is not `.sanctuaryWall` holds. Corner-only contact and liquids never
  hold.
- Moves: one cell in 8 directions, to a place where it is held. A diagonal needs
  one of its two orthogonal half-steps to fit, so it rounds inner and outer
  corners. Its own moves never enter lava, acid or fire.
- Chase: `creature-flight`'s closing step among held places, otherwise it holds
  still. One exception: with no closing step, the target below in overlapping
  columns and no blocking, liquid or fire cell in the body's four columns between
  it and the target, it lets go and drops.
- Wander: follows a floor or ceiling sideways, at most one row up or down, turns
  round when blocked, and climbs down from a bare wall. Wandering and idle never
  drop it from a surface.
- Falling: when it fits but is not held (let go, or the surface dug, burnt or
  blasted away), it falls one cell per tick in every living state, without
  damage, until held. `velocity` stays zero while falling.
- `canStand` means held. Terrain kills it only when a blocking cell is in its
  body. Once `creatures-fall-instead-of-dying` has landed, its rules replace
  this and the "without damage" above: a blocking cell alone does not kill, and
  landing costs what it costs the witch.
- World edge: cells outside the Cave Run extents block a climber. Neither they
  nor unloaded streamed cells hold it from beside or above.
- Stunned, unconscious and frozen bodies belong to
  `creature-knockouts-and-freezing`. This goal only tests that a climber drops
  from a ceiling in those states and climbs again afterwards.
- No random draws, no new saved field. Bump `SaveCodec.rulesVersion`.
- Health, bite, speed, detection and spawn rules are unchanged.
- Update `docs/interfaces/creatures.md` and the movement comment in
  `Sources/SandboxScenarios/Scenarios/CreatureSpeciesGallery.swift`.
- Showcase: a crystalstalker crosses a ceiling and comes down a wall to the
  player, and a second one drops when the ceiling it hangs from is dug away, in
  `Sources/SandboxScenarios/Scenarios/` with its `SandboxCatalog.all` line.
- Expected to move: `testFactoryFallsBackToGroundWalkerForDeferredModes` (which
  `creature-flight` points at `.climber`), generated-world pins that hold a
  crystalstalker and scenario fingerprints that contain one.
- Accepted limits: it waits under a lip, on rock directly above the player and
  wherever the route first leads away. It is drawn upright on walls and
  ceilings, and its gait runs backwards on the way down.
- Non-goals: route search, waypoint patrol, leaping or aimed pounce (the
  straight drop is in scope), turned or tilted sprites, climbing animation,
  spawn rules and ceiling spawning (`cave-run-creature-habitat-gaps`), other
  species, swimming (`slimeskimmer-swims`), flight.

## Acceptance

Tests use built layouts; any generated world comes from `DailyWorld.seeds`.

- [ ] From a floor it reaches and damages a player on a ledge that only a
  vertical wall leads to; a ground walker in the same layout does not.
- [ ] It damages a player with its bite while it is on a wall.
- [ ] It crosses a flat ceiling without touching the floor, and passes one inner
  and one outer corner of its body size.
- [ ] On every tick of the climbing tests its body overlaps no blocking cell and
  is held unless falling.
- [ ] On a ceiling over a player out of bite reach, with overlapping columns and
  an open drop, it lets go, lands and bites. It does not drop without the
  overlap, or with rock, liquid or fire in between.
- [ ] Under a lip that no closing step passes it holds its position for 300
  ticks.
- [ ] A wandering or idle one on a wall or ceiling stays attached.
- [ ] With its ceiling dug away, idle and chasing, it falls one cell per tick,
  lands with unchanged health and hunts on.
- [ ] Sand holds it from below but not from beside or above. Liquid never holds
  it.
- [ ] `.sanctuaryWall`, unloaded streamed cells and a hole in the Cave Run border
  do not hold it from beside or above, and it does not leave the world.
- [ ] A stunned one drops from a ceiling, gets up and climbs again. A frozen one
  drops and climbs again after thawing.
- [ ] A test loops over every movement mode and names the expected stepper.
- [ ] Same-seed runs give equal digests on one and on several workers, and a save
  and load mid-climb and mid-fall continues identically, in Cave Run and in a
  streamed run.
- [ ] The showcase shows the wall, the ceiling and the drop within its time box,
  a test asserts each, and the MP4 path is in the QA evidence.
- [ ] `## Result` lists every moved pin and fingerprint with its reason, the
  creature tick cost measured against the ground walker, the accepted limits and
  turned sprites as a follow-up.

## Result

Written at delivery.
