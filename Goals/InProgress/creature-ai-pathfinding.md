---
id: creature-ai-pathfinding
title: Cave-aware chase, ambush, and leash behavior
status: inprogress
priority: 35
track: noita
depends: [creature-species-framework]
blocked-by: []
areas: [entities]
---

## Why
The current chase only steps left or right on the same row, so a creature below the player or across a shaft stalls. Noita enemies navigate tunnels, drop down shafts, and ambush from side passages.

## Scope
Replace horizontal-only chase with a bounded, deterministic search (BFS or flow field) over loaded, walkable cells, including jumps, drops, and mode-specific traversal. Cache paths and cap searched cells per tick so one creature cannot scan the world. Add leash, give-up, ambush, and patrol-route behavior. Pathfinding reads the published snapshot and never mutates terrain.

## Acceptance
- A ground chaser spawned at the pad descends a shaft and reaches the player within a bounded tick count for a fixed seed. - A flyer and a climber reach targets separated by a wall or floor. - Per-tick path search is capped and benchmarked; no full-world scan. - Leash and give-up tests pass; deterministic replay is unchanged for the same seed and inputs.
