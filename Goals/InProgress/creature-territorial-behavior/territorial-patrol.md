---
id: territorial-patrol
title: Patrol behavior between territory waypoints
status: inprogress
priority: 25
complexity: 5
track: noita
depends: [territory-component]
blocked-by: []
areas: [creature-ai, entities]
runner: claude
group: creature-territorial-behavior
---

## Why

Creatures patrol their territory when the player is more than 2 chunks away, making the world feel alive and reactive without requiring full factions or social AI.

## Scope

- Patrol state integrated into `Creature.State` (or reuse `wander` with waypoint targets)
- Creatures follow territory waypoints in deterministic order when player > 2 chunks away
- Uses existing `CreatureMovementStepper` for movement (ground, hopper, etc.)
- Waypoint progression: advance to next waypoint when within 1 cell, loop back to first
- Player proximity check: if player enters 2 chunks, interrupt patrol and switch to chase/aggro (see territorial-aggro)
- Reads published snapshot; never mutates terrain

Out of scope: aggro chase logic (see territorial-aggro), infighting (see creature-factions-and-packs).

## Acceptance

- [ ] Creature assigned to a territory patrols its waypoints when player > 2 chunks away
- [ ] Patrol waypoints are visited in deterministic order and loop
- [ ] Patrol interrupts when player comes within 2 chunks
- [ ] Uses existing stepper (no new movement code)
- [ ] Deterministic: same seed + inputs = identical patrol routes
- [ ] `swift test --parallel -c release` passes for new tests
- [ ] Xcode macOS Debug build succeeds

## Inherited from creature-pathfinding-waypoints

The text above predates the delivered follower; where they differ, this holds.

- The follower (`Sources/SimulationCore/Session/CreaturePathing.swift`,
  `Creature.requestPath` / `advanceAlongPath`) runs only in `.chase`;
  `requestPath` drops path state in wander and idle. Extend it to the patrol
  state instead of adding a second follower.
- Only ground-walking non-turret creatures follow paths, and only in Cave Run.
  `ChimeWarden` is not a `Creature`.
- Ground walkers change height by one-cell hops only; a waypoint on another
  height can be unreachable and falls back to horizontal stepping.
