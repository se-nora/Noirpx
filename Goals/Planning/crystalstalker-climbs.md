---
id: crystalstalker-climbs
title: Let the crystalstalker climb walls and ceilings
status: planning
priority: 44
complexity: 7
track: noita
depends: [creature-flight]
blocked-by: []
areas: [creature-ai, entities, sim-rules, streaming, sandbox-scenarios]
runner: claude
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

- A climber stepper. A step is allowed when the whole body fits in open cells
  and at least one solid cell touches the body from below, from the side or from
  above. It can go round inner and outer corners.
- Reuse the "body fits" check and the two-dimensional chase step of
  `creature-flight`. The climber adds only the need for a surface.
- Chasing takes the step that brings it closer to its goal, with a fixed order
  for ties and no RNG beyond what wandering uses today. When no surface leads
  closer, it waits or patrols the surface it is on.
- When its last surface is dug, burnt or blasted away, it falls until it touches
  a surface again instead of dying at once. Assumption: the fall does no damage.
- A frozen or stunned climber lets go and falls the same way. If
  `creature-knockouts-and-freezing` has merged, use its drop.
- Liquids, sand and other loose material are not a surface to hold on to.
- Health, bite, speed and detection keep their values.
- Both runs use it. `SaveCodec.rulesVersion` goes up by one from its value on
  `main`. Update `docs/interfaces/creatures.md`.
- Showcase: a crystalstalker crosses a ceiling, comes down a wall to the player,
  and a second one drops when the ceiling it hangs from is dug away.
- Non-goals: spawn rules and spawning on ceilings
  (`cave-run-creature-habitat-gaps`), other species, turned or tilted sprites,
  leg animation, jumping off to attack, full path search, swimming
  (`slimeskimmer-swims`), flight.

## Acceptance

- [ ] From a floor, a crystalstalker reaches a player who stands on a ledge that
  only a vertical wall leads to. A ground walker in the same place does not.
- [ ] It crosses a flat ceiling without touching the floor.
- [ ] It passes one inner and one outer corner of its body size.
- [ ] On every tick of these tests its body overlaps no solid cell and touches a
  surface, except while falling.
- [ ] With its surface removed it falls, lands alive and goes on hunting.
- [ ] A frozen one falls from the ceiling and moves again after thawing.
- [ ] It does not climb out of the world edge, nor hold on to liquid or sand.
- [ ] A test loops over all movement modes and shows that only `.climber`
  changed its stepper.
- [ ] One test in Cave Run and one in the Streamed Run show climbing. In the
  Streamed Run a climber at the edge of loaded terrain treats unloaded cells as
  a wall.
- [ ] Two runs with the same seed and inputs give the same digest.
- [ ] The cost per creature tick is measured against the ground walker and
  stated in `## Result`.
- [ ] The showcase shows the ceiling, the wall and the fall within its time box.
