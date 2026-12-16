---
id: creature-pathfinding-unblock
title: Creature pathfinding (unblocked approach)
status: inprogress
priority: 34
complexity: 4
track: noita
depends: [creature-species-framework, creature-mobility-archetypes, host-sim-thread-infra, creature-pathfinding-core, creature-pathfinding-waypoints]
blocked-by: []
areas: [entities, ai]
group: creature-pathfinding-unblock
runner: claude, opencode
---

## Why
`creature-ai-pathfinding` in Todo blocked 3 passes. Creatures spawn but don't navigate — they're turrets. Hostile caves pillar requires mobile threats. This replaces the blocked approach with a simpler, shippable first step split into two coherent slices: (1) core A* pathfinder on chunk grid with material-aware costs, and (2) creature waypoint following and replan integration.

## Scope

### Sub-goals (must all merge before this parent dispatches)
- `creature-pathfinding-core` — A* on 64×64 chunk grid, `PathRequest`/`PathResult`, `ChunkGridGraph`, `MaterialCostTable`, deterministic, per-tick search cap, resumable, cache.
- `creature-pathfinding-waypoints` — `WaypointPath` per creature, `requestPath`/`advanceAlongPath`, replan every 8 ticks, state machine integration (.chase uses pathfinder), fallback to horizontal stepper.

### In this parent goal
- Parent goal is a container; all implementation lives in sub-goals.
- Old `creature-ai-pathfinding` goal marked Dropped.

## Acceptance
- [ ] Both sub-goals merged: `creature-pathfinding-core`, `creature-pathfinding-waypoints`
- [ ] ChimeWarden patrols between waypoints using pathfinder
- [ ] Creature chases player through tunnels, around liquids, avoids solid
- [ ] 50 concurrent pathfinds/tick < 1ms p95 (Release)
- [ ] Deterministic: same world + same spawns = identical paths
- [ ] Old `creature-ai-pathfinding` goal → Dropped
- [ ] `swift test --parallel -c release` passes
- [ ] Xcode macOS Debug build succeeds