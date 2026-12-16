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
- [x] Both sub-goals merged: `creature-pathfinding-core`, `creature-pathfinding-waypoints`
- [ ] ChimeWarden patrols between waypoints using pathfinder (not met; patrol moved to `territorial-patrol`)
- [x] Creature chases player through tunnels, around liquids, avoids solid (narrowed: hand-built layout, see Result)
- [x] 50 concurrent pathfinds/tick < 1ms p95 (Release) (50 requests per tick under a shared node cap, see Result)
- [x] Deterministic: same world + same spawns = identical paths
- [x] Old `creature-ai-pathfinding` goal → Dropped
- [x] `swift test --parallel -c release` passes (by the delivery gate)
- [x] Xcode macOS Debug build succeeds (by the delivery gate)

## Result

Creature pathfinding shipped in the two sub-goals, core (0.324.0) and waypoint
following (0.348.0). This delivery changes goal files only. Creature patrol was
not built.

- **Patrol: not met.** No creature patrols between waypoints; the follower
  runs only in `.chase`. `ChimeWarden` is not a `Creature`, belongs to Beacon
  Run and walks its own horizontal patrol, so it is not wired to the
  pathfinder. `territorial-patrol` owns creature patrol on the follower.
- **Chase: met in a narrowed form.** Hand-aligned layout, water crossed,
  one-cell steps, lava and solid rejected. No test has a chaser going around
  a liquid: a dry route beating a lava one is shown for the pathfinder only.
  Chasing a moving player is untested
  (`creature-chase-moving-target`), and how often paths engage in generated
  caves is unmeasured (`creature-pathing-generated-caves`).
- **Timing:** `PathfinderTests/testSlowTierTimingOnGeneratedCave`, Release,
  three runs on this Mac (1-minute load 7 to 8): p95 887, 848 and 823 us,
  median 848 us. That is 50 requests submitted per tick under the shared
  250-node cap, not 50 searches finished per tick; 42 of 50 had a path within
  200 ticks. The test does not assert the 1 ms budget.
- **Determinism:** met. A resumed save starts with an empty pathfinder and can
  differ from an uninterrupted run once a creature is chasing.
- **Checks:** pathfinding suites and showcase chase test 48 passed, 1 skipped
  (the slow timing test, run separately above); `scripts/checks.sh --quick`
  passed. The full Release suite and the macOS Debug build are run by the
  delivery gate (`merge-goal.sh --checks full`).
- **Showcase:** exempt, nothing visible changes.

Unverified: iPhone performance, the running app, chase behaviour in generated
terrain.