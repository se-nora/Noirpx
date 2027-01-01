---
id: territorial-patrol-real-terrain
title: Make territory patrols cross real streamed terrain
status: inprogress
priority: 40
complexity: 5
epic: creatures
depends: [territorial-patrol]
blocked-by: []
areas: [creature-ai, entities, streaming]
runner: claude
refinement-costs: 1.83
refinement-costs-general-purpose: 1.35
refinement-costs-manager: 0.48
---

## Why

A creature that patrols its territory turns around at every bump of the cave
floor. In the seeded run `StreamedTerritoryPatrolRunTests` pins, patrolling
members reach 0 waypoints and give up on 121, so a patrol looks like pacing on
the spot. The showcase shows only 8 cells of walk after 120 idle ticks. PLAN.md
pillar 3 (Hostile caves).

## Scope

- A patrolling member moves with `Creature.pathMove` (a walk, else a one-row hop
  on safe footing) toward its waypoint's column, instead of the flat stepper. It
  hops up first when the waypoint is at or above it, else down first. When it
  cannot move, it takes the next waypoint, as today. A caster or any other
  creature that wanders without patrolling moves as today.
- Waypoints stay as `TerritoryGenerator` makes them, and arrival stays "within
  one column". Placing them on standable ground is ruled out: the generator is a
  pure function of seed and tile, and the chunks of a territory may not be
  loaded when a member appears. A path search is ruled out too: patrol stays
  steering, so 162 creatures cost no search.
- If `creature-pathing-generated-caves` has landed, use the move function it
  leaves in that place, with its hop height.
- First measure, over the pinned seeded run, arrivals and blocked skips with the
  new move. If there is still no arrival, do not tune the run: end BLOCKED with
  the figures and name `creature-pathing-generated-caves` as the dependency.
- Rework the showcase `streamed-territory-patrol`: a member that walks against
  its plain-wander direction, crosses at least one bump, arrives at a waypoint
  and turns to the next. Its first 120 ticks stay idle
  (`Creature.idleTicksBeforeWander`); do not change that constant for it. The
  time box ends within 60 ticks after the arrival.
- Bump `SaveCodec.rulesVersion` once. No layout change.
- Non-goals: chasing (`streamed-creature-pathing`), patrol by hoppers, burrowers
  or flyers, rests at waypoints, the 128-cell boundary, waypoint count.

## Acceptance

- [ ] The scripted run in `StreamedTerritoryPatrolRunTests` records at least one
      real arrival, pinned, and `## Result` gives arrivals and blocked skips
      before (0 and 121) and after.
- [ ] A patrolling member crosses a one-row bump and a one-row drop. It takes
      the next waypoint at a wall it cannot hop and at a hazard, and never
      steps into acid, fire or lava.
- [ ] A creature of the same kind without a territory moves exactly as before on
      the same ground.
- [ ] Interrupt and resume still hold: the member stops patrolling when the
      character is within `Creature.patrolMinPlayerDistance` and chases when the
      character enters its territory.
- [ ] `testStreamedTerritoryBehaviorUsesNoPathing` and `TerritoryGeneratorTests`
      pass unmodified.
- [ ] Two runs with equal seed and inputs give equal per-tick digests with one
      worker and with several.
- [ ] Cave Run goldens and fingerprints do not move. Every moved streamed golden
      or fingerprint is re-recorded and named in `## Result`.
- [ ] `StreamedTerritoryPatrolScenarioTests` pins the bump, the arrival, the turn
      to the next waypoint and the contrast with plain wander, all inside the
      time box.
- [ ] The patrol decision in PLAN.md, "Territories" in
      `docs/interfaces/world-streaming.md` and `docs/interfaces/save-format.md`
      state the move and the new rules version.
