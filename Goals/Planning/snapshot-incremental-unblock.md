---
id: snapshot-incremental-unblock
title: Unblock incremental snapshots (dirty-chunk tracking, copy-on-write)
status: planning
priority: 10
track: infra
depends: []
blocked-by: []
areas: [sim-engine, renderer]
---

## Why

`snapshot-incremental` has been `blocked` for 3+ consecutive passes (runtime block). It is the critical path blocker for `sim-parallel-chunks`, `world-streaming`, and `world-continuous-descent` — all required for Noita-scale worlds. The project owner has authorized optimizations to remove blockers ("Es ist okay, Optimierungen vorzunehmen, um die Blocker loszuwerden"). This goal restarts the work with a narrowed, achievable scope: dirty-chunk tracking and copy-on-write chunk snapshots, without full dirty-rect pixel tracking.

## Scope

- Add `dirtyChunks: Set<ChunkKey>` to `Simulation` / `CaveRun` — marked when any cell in a chunk changes (material, heat, entity)
- `SimulationSnapshot` already contains `chunks: [ChunkKey: ChunkSnapshot]`. Change `ChunkSnapshot` to be copy-on-write: on tick start, only clone chunks in `dirtyChunks`; others are shared `Sendable` references
- Publisher side: worker thread builds `SnapshotBundle` with incremental `chunks` (only dirty) + `fullChunkKeys` (for renderer to know what's valid). Clear `dirtyChunks` after publish.
- Renderer side: `MetalRenderer` merges incremental chunks into its resident texture atlas; no full-world texture rebuild
- Perf guard: `IncrementalSnapshotTests` asserts dirty-chunk count ≤ 5% of active chunks in typical cave run (sand avalanche, fire spread)
- Keep deterministic digest: `SimulationSnapshot.digest` still hashes full logical world (unchanged); incremental is publish optimization only

Out of scope: dirty-rect pixel tracking, GPU partial texture uploads, entity snapshot incrementals (creatures, projectiles, debris — full for now).

## Acceptance

- `IncrementalSnapshotTests` passes: dirty-chunk ratio ≤ 5% in `cave_run` and `sand_avalanche` benchmark scenes
- `SimBenchmark` `cave_run` scene: publish time (P95) ≤ 2 ms in Release (baseline ~50 µs raster, ~2.7 µs tick)
- `SnapshotDigestTests.testDigestInvariance` passes — incremental publish does not change digest
- `swift test --parallel -c release` full suite passes
- `sim-parallel-chunks`, `world-streaming`, `world-continuous-descent` can remove `blocked-by: [snapshot-incremental]` after merge

## Note

If the previous blocked implementation has salvageable code, the architect should review it. This goal replaces the blocked one; the old `Goals/Blocked/snapshot-incremental.md` should be dropped (see separate drop action).