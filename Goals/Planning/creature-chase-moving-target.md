---
id: creature-chase-moving-target
title: Prove chasing a moving player and routes around liquids
status: planning
priority: 45
complexity: 4
track: noita
depends: [creature-pathfinding-waypoints]
blocked-by: []
areas: [entities, ai]
runner: claude
---

## Why
The delivered chase is proven only against a still player on a hand-built
layout. A held goal can lag a moving player by up to 8 ticks or 16 cells.

## Scope
- A test on a fixed layout where the player keeps walking away.
- A test of a route around a liquid in generated terrain, beside the
  measurement in `creature-pathing-generated-caves`.
- Fix what these tests show to be broken.

## Acceptance
- With the player walking away on a fixed layout, the chaser keeps following
  paths and reaches attack within a bounded tick count.
- On a fixed generated seed, a chaser takes the dry route around a liquid when
  one of equal length exists.
