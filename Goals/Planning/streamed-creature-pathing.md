---
id: streamed-creature-pathing
title: Waypoint path following for streamed-world creatures
status: planning
priority: 30
complexity: 6
track: noita
depends: [territory-component]
blocked-by: []
areas: [creature-ai, entities]
runner: claude
---

## Why
Territories and their patrol waypoints exist only in the streamed world, while
the path follower (`Sources/SimulationCore/Session/CreaturePathing.swift`) runs
only in Cave Run. Waypoints are derived from the seed without reading terrain,
so they can lie in rock. `territorial-patrol` could pass its tests while no
creature reaches a waypoint. Decide this before briefing that goal, either as
its own pass ahead of it or folded into its scope.

## Scope
- Run the existing follower for ground walkers in the streamed world; no second
  follower.
- Move a territory waypoint onto a reachable floor cell before use, without
  changing the generated `TerritoryComponent`.
- Fold any state that behavior reads into `appendCreatureDigest`.

## Acceptance
- A streamed ground creature given a waypoint on open floor reaches it on a
  fixed seed.
- A waypoint inside rock resolves to a floor cell or is skipped, never a
  creature stuck against it.
- Identical seed and inputs give identical routes, and Cave Run behavior is
  unchanged.
