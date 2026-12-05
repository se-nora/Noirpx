---
id: snapshot-incremental-unblock
title: Unblock incremental snapshots (dirty-chunk tracking, copy-on-write)
status: inprogress
priority: 10
complexity: 3
track: infra
depends: [snapshot-incremental-1-dirty-tracking, snapshot-incremental-2-cow-chunks, snapshot-incremental-3-incremental-snapshot, snapshot-incremental-4-bundle-publication, snapshot-incremental-5-renderer-atlas, snapshot-incremental-6-perf-tests]
blocked-by: []
areas: [sim-engine, renderer]
runner: claude, opencode
---

## Why

`snapshot-incremental` has been `blocked` for 3+ consecutive passes (runtime block). It is the critical path blocker for `sim-parallel-chunks`, `world-streaming`, and `world-continuous-descent` — all required for Noita-scale worlds. The project owner has authorized optimizations to remove blockers ("Es ist okay, Optimierungen vorzunehmen, um die Blocker loszuwerden"). This goal restarts the work with a narrowed, achievable scope: dirty-chunk tracking, copy-on-write chunk snapshots, incremental snapshot publication, and renderer texture atlas, without full dirty-rect pixel tracking.

## Scope

This parent goal coordinates six sub-goals that together implement incremental snapshot publication:

1. **snapshot-incremental-1-dirty-tracking** (sim-engine): Add `dirtyChunks: Set<ChunkPosition>` to `Simulation` and mark chunks dirty on any cell mutation (material, thermal, entity). Clear after publish.

2. **snapshot-incremental-2-cow-chunks** (sim-engine): Refactor `ChunkSnapshot.cells` and `thermalStates` to copy-on-write storage (e.g., `ManagedBuffer` wrapper). Unchanged chunks share buffers; only dirty chunks allocate new buffers. `ChunkSnapshot` remains `Equatable, Sendable`.

3. **snapshot-incremental-3-incremental-snapshot** (sim-engine): Change `SimulationSnapshot.chunks` from `[ChunkSnapshot]` to `IncrementalChunks { dirty: [ChunkSnapshot]; fullKeys: Set<ChunkPosition>; allCount: Int }`. `Simulation.snapshot` populates only dirty chunks; `fullKeys` = all valid chunk positions for renderer validity. `digest` still hashes full logical world via `fullKeys` in sorted order.

4. **snapshot-incremental-4-bundle-publication** (sim-engine): Update `SnapshotBundle.from()` to read incremental `SimulationSnapshot` and construct bundle carrying incremental chunks + `fullChunkKeys`. Worker thread calls `simulation.clearDirtyChunks()` after reading. `DoubleBuffer<SnapshotBundle>` write path unchanged.

5. **snapshot-incremental-5-renderer-atlas** (renderer): `MetalRenderer` maintains resident texture atlas keyed by `ChunkPosition`. On new `SnapshotBundle`, upload only dirty chunk rects via `replace(region:)`. Render full-screen quad sampling atlas. `WorldMap` merges dirty chunks incrementally. Fallback to full rebuild if >50% dirty or missing chunks.

6. **snapshot-incremental-6-perf-tests** (sim-engine): Add `IncrementalSnapshotTests` asserting dirty-chunk ratio ≤ 5% in `cave_run` and `sand_avalanche` (1000 ticks); `SimBenchmark` publish P95 ≤ 2ms (M3 Release); `SnapshotDigestTests.testDigestInvariance` passes. Full suite green.

Out of scope: dirty-rect pixel tracking, GPU partial texture uploads (atlas is full texture, partial `replace`), entity snapshot incrementals (creatures, projectiles, debris — full for now). `ResidentSnapshot` (parallel prototype) out of scope but benefits from SG-2 COW automatically.

## Acceptance

- All six sub-goals merged to `Goals/Todo/` via `merge-goal.sh`
- `IncrementalSnapshotTests` passes: dirty-chunk ratio ≤ 5% in `cave_run` and `sand_avalanche` (1000 ticks, fixed seed)
- `SimBenchmark` `cave_run` scene: publish time (P95) ≤ 2 ms in Release on M3 Mac (worker-thread `SnapshotBundle` construction only)
- `SnapshotDigestTests.testDigestInvariance` passes — incremental publish does not change digest
- `MetalRenderer` draw time (P95) ≤ 2 ms for `cave_run` (dirty uploads only)
- Visual parity with full rasterize baseline (verified by `CaptureComparison` tool)
- `swift test --parallel -c release` full suite passes
- `sim-parallel-chunks`, `world-streaming`, `world-continuous-descent` can remove `blocked-by: [snapshot-incremental]` after merge

## Note

If the previous blocked implementation has salvageable code, the architect should review it. This goal replaces the blocked one; the old `Goals/Blocked/snapshot-incremental.md` should be dropped (see separate drop action).