---
id: sim-scratch-buffers
title: Pre-allocated ChunkScratch buffers per worker
status: planning
priority: 40
complexity: 8
runner: claude
track: perf
depends: []
blocked-by: []
areas: [sim-engine]
---

## Why
`Simulation.advance()` allocates a `MaterialAction` struct with 5 heap arrays (writes, moved, thermalTransfers, thermalWrites, explosions) for every acting cell each tick. On dense scenes this dominates the hot loop. Pre-allocated `ChunkScratch` buffers reused across cells eliminate per-cell heap allocations while preserving cell order, RNG consumption, and digest.

## Scope
- Add `Sources/SimulationCore/Session/ChunkScratch.swift` with pre-allocated fixed-capacity arrays for cell writes, moved positions, thermal transfers, thermal writes, and explosion inputs.
- Replace per-cell `MaterialAction` array ownership in `Simulation.advance()` with writes into a single shared `ChunkScratch` instance per tick.
- `MaterialAction` becomes a non-owning view/projection over `ChunkScratch` buffers.
- Keep traversal order (chunk-row-band-major), `movedStamp` deduplication, and RNG consumption identical.
- Clear scratch buffers at the start of each tick; no stale state across ticks.

## Acceptance
- Instruments (Release, `cave_run`): 0 `MaterialAction` array allocations per tick.
- All `SimulationCoreTests` pass determinism replay unchanged.
- Digest identical across all `SimBenchmark` scenes.
- P95 tick ≤ 3.5µs (baseline 2.7µs); P50/P95/MAX recorded in PLAN.md.
- One-time local Instruments Allocations run of SimBenchmark `cave_run` (Release): 0 `MaterialAction` allocations attributed to `Simulation.advance()`; recorded in Result.

## Rewrite before dispatch
The 3.5 us P95 acceptance bar is unrealistic.
Fix this, then remove this section, before moving the goal to Todo.

## Result
