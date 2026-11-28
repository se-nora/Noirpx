---
id: creature-pathfinding-unblock
title: Creature pathfinding (unblocked approach)
status: planning
priority: 45
track: noita
depends: [creature-roster-breadth, host-sim-thread-infra]
blocked-by: []
areas: [entities, ai]
---

## Why
`creature-ai-pathfinding` in Todo blocked 3 passes. Creatures spawn but don't navigate — they're turrets. Hostile caves pillar requires mobile threats. This replaces the blocked approach with a simpler, shippable first step: A* on chunk grid with material-aware costs, deterministic, no dynamic obstacles.

## Scope
- `PathRequest` (start, goal, max cost)
- `ChunkGridGraph` (64×64 nodes = chunks)
- Material traversal costs (solid=∞, liquid=high, gas=low, empty=1)
- `Pathfinder` system on simulation worker, caches paths per tick
- Creatures follow waypoints; replan every N ticks

## Acceptance
- [ ] ChimeWarden patrols between waypoints using pathfinder
- [ ] Creature chases player through tunnels, around liquids, avoids solid
- [ ] 50 concurrent pathfinds/tick < 1ms p95 (Release)
- [ ] Deterministic: same world + same spawns = identical paths
- [ ] Old `creature-ai-pathfinding` goal → Dropped