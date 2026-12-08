---
id: territorial-patrol
title: Patrol behavior between territory waypoints
status: todo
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
