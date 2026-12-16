---
id: creature-pathing-generated-caves
title: Measure and widen waypoint chasing in generated cave terrain
status: planning
priority: 45
complexity: 6
track: noita
depends: [creature-pathfinding-waypoints]
blocked-by: []
areas: [entities, ai]
runner: claude
---

## Why
Ground chasers follow pathfinder waypoints on hand-built layouts. How often
they do so in generated Cave Run terrain is unmeasured: a tunnel straddling two
tile rows, or a climb above one cell, silently falls back to horizontal
chasing.

## Scope
- A test over a few fixed seeds that counts chase ticks moved by a path against
  ticks moved by the fallback.
- Measure the pathing phase's per-tick cost
  (`PathfinderTests/testSlowTierTimingOnGeneratedCave` or equivalent).
- Fix the largest cause of fallback, for example a jump or fall link, or a
  looser vertical rule in `receivePath`.
- A visible change: it needs a showcase scenario.

## Acceptance
- The path-used share on the fixed seeds is reported and is higher than before
  the change.
- No new test takes over 3s and the streamed golden does not move.
- A showcase scenario shows a chase that fell back before the change; its
  rendered MP4 path is part of the QA evidence.
