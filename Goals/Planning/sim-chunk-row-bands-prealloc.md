---
id: sim-chunk-row-bands-prealloc
title: Pre-allocate chunk row-band structures
status: planning
priority: 30
complexity: 4
track: perf
depends: []
blocked-by: []
areas: [sim-engine]
runner: claude
---

## Why
`chunksByY: [Int: [ActiveChunk]]` dictionary is allocated fresh each `advance()` call to group active chunks by Y-band for row-major processing. This per-tick dictionary + array allocation is unnecessary — the number of bands and max chunks per band are bounded by world size. A reusable `ChunkRowBands` buffer on `Simulation` cleared each tick eliminates this allocation.

## Scope
- Add `rowBands: ChunkRowBands` field to `Simulation` with pre-allocated arrays per Y-band.
- In `advance()`, clear and reuse `rowBands` instead of allocating `chunksByY: [Int: [ActiveChunk]]`.
- Band count and max chunks per band determined by `worldRect`.
- Preserve chunk-row-band-major traversal order and `dirtyRect` culling.

## Acceptance
- Instruments (Release): 0 `chunksByY` dictionary allocation per tick.
- P95 tick ≤ 3.5µs (baseline 2.7µs); P50/P95/MAX recorded in PLAN.md.
- All `SimulationCoreTests` pass determinism replay.
- `RowBandsReuseTests`: buffer cleared each tick, no stale entries.

## Rewrite before dispatch
The 3.5 us P95 acceptance bar is unrealistic. Settle it after `sim-retire-scan-schedule`.
Fix this, then remove this section, before moving the goal to Todo.

## Result