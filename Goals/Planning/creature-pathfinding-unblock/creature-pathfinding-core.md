---
id: creature-pathfinding-core
title: Core A* pathfinder on chunk grid with material-aware costs
status: planning
priority: 45
complexity: 7
track: noita
depends: [host-sim-thread-infra]
blocked-by: []
areas: [entities, ai]
runner: claude, opencode
group: creature-pathfinding-unblock
---

## Why

Hostile caves need mobile threats. Current creatures are turrets — they spawn but don't navigate. The blocked `creature-ai-pathfinding` attempted a cell-level BFS/flow field that stalled three passes. This replaces it with a simpler, shippable first step: A* on the existing 64×64 chunk grid (1 node per chunk) with material-aware traversal costs, deterministic tie-breaking, and a per-tick search cap so no creature can scan the world.

Dependent goals waiting: `territory-component` (patrol waypoints), `territorial-patrol` (waypoint following), `territorial-aggro` (aggro chase), `creature-boss-encounters` (boss movement), `creature-factions-and-packs` (pack movement and creature-vs-creature chase).

## Scope

### In this slice

1. **`PathRequest`** — `(start: CellPosition, goal: CellPosition, maxCost: Int, requesterId: UInt64, speciesMovementMode: CreatureSpecies.MovementMode, seed: UInt64)` for deterministic tie-breaking.

2. **`PathResult`** — `(path: [CellPosition]?, cost: Int, found: Bool, searchedNodes: Int, partial: Bool)`. Path is a sequence of chunk-aligned cell positions (lower-left of each chunk), or nil if no path within `maxCost`. `partial: true` means the cap was hit before reaching the goal; the returned path is the best-so-far prefix.

3. **`ChunkGridGraph`** — 64×64 nodes, one per chunk. Node index = `chunkX * 64 + chunkY`. Neighbors = 8-directional (orthogonal + diagonal). Orthogonal cost = base cost of neighbor chunk; diagonal cost = base cost × √2 ≈ base cost × 1.414 (fixed-point 1414/1000). Node is impassable if chunk is entirely solid (all 64×64 cells are `blocksCharacter`).

4. **`MaterialCostTable`** — per-material traversal cost (chunk cost = max material cost in chunk, or 1 if empty):
   - `empty`: 1
   - `gas` (steam, fire, smoke): 2
   - `liquid` (water, oil, lava, acid, blood, slime, magicLiquid): 10
   - `soft solid` (sand, gold, gunpowder): 5 (diggable but slow)
   - `hard solid` (rock, pitch, ice, sanctuaryWall): 1000 (effectively ∞; `blocksCharacter` check also catches these)
   - Cost table is `Sendable`, built once at startup from `Material` registry.

5. **`Pathfinder` system** — runs on simulation worker thread (per `host-sim-thread-infra`). Accepts batch of `PathRequest` per tick, processes up to `maxSearchNodesPerTick` total (default 2000). Uses binary heap (array-backed) for open set, array for closed set, deterministic tie-breaking: when costs equal, prefer lower node index (upper-left chunk first). Caches `PathResult` per `(requesterId, goalChunk)` for the tick; reuses if same requester asks for same goal within replan window.

6. **Per-tick cap enforcement** — if a single request would exceed `maxSearchNodesPerTick`, it yields after the cap and returns `partial: true` with best-so-far path. Next tick continues from open set (resumable A*).

7. **Tests** — deterministic pathfinding: same seed + same world + same requests = identical paths and search counts. Edge cases: solid wall blocking, liquid detour, diagonal corner-cutting prevention (don't cut corners where both orthogonal neighbors are solid). Benchmark: 50 concurrent requests/tick < 1ms p95 Release build.

### Out of scope

- Creature integration (waypoint following, replan cadence, state machine changes) — see `creature-pathfinding-waypoints`.
- Dynamic obstacles (other creatures, projectiles, player) — paths are computed against static snapshot; replan handles changes.
- Multi-level pathfinding (shafts, vertical transitions) — chunk grid is 2D; vertical movement handled by stepper.
- Flow fields, hierarchical pathfinding, JPS — single-source A* with cap is sufficient for 50 concurrent.

## Acceptance

- [ ] `PathRequest` / `PathResult` / `ChunkGridGraph` / `MaterialCostTable` / `Pathfinder` types exist in `Sources/SimulationCore/AI/` (new folder), all `Sendable`, `Equatable`.
- [ ] A* finds path around solid wall, prefers empty over liquid, avoids gas when empty available.
- [ ] Deterministic: 100 seeds × same world × same requests produce identical `PathResult` (path cells, cost, searchedNodes).
- [ ] Per-tick cap enforced: 50 requests with long paths, `maxSearchNodesPerTick=2000`, no tick exceeds 1ms p95 (Release).
- [ ] Resumable: request exceeding cap returns `partial: true`; next tick continues and completes.
- [ ] Cache hit: same requester + same goal within 8 ticks returns cached result without re-search.
- [ ] Corner-cutting prevented: diagonal move allowed only if both orthogonal neighbors are passable.
- [ ] `swift test --parallel -c release` passes for new tests in `Tests/SimulationCoreTests/PathfinderTests.swift`.
- [ ] Xcode macOS Debug build succeeds.

## Evidence Required

- Diff showing new files: `Sources/SimulationCore/AI/PathRequest.swift`, `PathResult.swift`, `ChunkGridGraph.swift`, `MaterialCostTable.swift`, `Pathfinder.swift`, `PathfinderCache.swift`.
- Test output: `swift test --parallel -c release` (default tier) passes, no test > 3s.
- Benchmark: `NOIRPX_SLOW_TESTS=1 swift test --parallel -c release --filter PathfinderTests/testPerformance` shows 50 requests/tick < 1ms p95.
- Replay test: `NOIRPX_SLOW_TESTS=1 swift test --parallel -c release --filter PathfinderTests/testDeterminism` shows zero divergence across 100 seeds.

## Risks

| Risk | Likelihood | Impact | Mitigation |
|------|------------|--------|------------|
| Chunk grid too coarse; creature gets stuck at chunk boundaries | Medium | High | Waypoint follower (next goal) handles sub-chunk steering; path is chunk centers, stepper walks toward next waypoint cell. |
| Liquid cost too low; creatures swim through lava | Low | Medium | Species `movementMode` in `PathRequest` — swimmers get different cost table (handled in follow-up). Ground walkers pay high liquid cost (10). |
| Diagonal corner-cutting through solid corners | Medium | High | Explicit check: require both orthogonal neighbors passable. Unit test covers corner case. |
| Cache staleness when world changes (digging, explosions) | Medium | Medium | Cache keyed by `(requesterId, goalChunk, worldTick)`. World changes increment `worldTick`; cache invalidates naturally. |
| Resumable A* open/closed set memory overhead | Low | Low | Max open set size = `maxSearchNodesPerTick`; arrays reused per tick; no heap allocation in hot path. |

## Blocked Items

None. Dependency `host-sim-thread-infra` merged at 0.84.0. `creature-roster-breadth` is external dep of parent but not required for core pathfinder.

## Rewrite before dispatch
Chunk cost as the maximum material cost, with solid at 1000, makes any chunk holding one solid cell nearly impassable.
Fix this, then remove this section, before moving the goal to Todo.
