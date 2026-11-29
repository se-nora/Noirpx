---
id: copy-on-write-chunks
title: Copy-on-write ChunkSnapshot (struct stays struct, conditional copy)
status: inprogress
priority: 10
track: infra
depends: [dirty-chunk-tracking]
blocked-by: []
areas: [sim-engine]
---

## Why

Second slice of `snapshot-incremental-unblock`. `ChunkSnapshot` is currently a struct with full `cells` and `thermalStates` arrays (4096 each). Building the full snapshot array every tick copies all chunks. With `dirtyChunks` from the previous goal, we can copy only dirty chunks and share unchanged ones — `ChunkSnapshot` stays a `Sendable` struct; we just construct the published array selectively.

## Scope

- Change `Simulation.snapshot` property (line 206-231) to build published chunks array:
  - Iterate `dirtyChunks` → create new `ChunkSnapshot` for each (copy cells + thermalStates)
  - For chunks not in `dirtyChunks`, reuse previous tick's `ChunkSnapshot` (shared reference)
  - Sort combined array by `ChunkPosition` (maintains digest determinism)
- `ChunkSnapshot` struct unchanged — remains `Equatable, Sendable` with full arrays
- No renderer changes, no bundle changes yet — this goal only optimizes snapshot construction on the worker thread
- Clear `dirtyChunks` after building snapshot (or let incremental bundle goal handle it)

## Acceptance

- `Simulation.snapshot` publishes array where dirty chunks are new copies, clean chunks are shared references (`===` identity check in test)
- Unit test: two ticks, only chunk A dirty on tick 2 → chunk B snapshot reference identical on tick 1 and 2
- `SnapshotDigestTests.testDigestInvariance` passes — digest unchanged vs full-copy baseline
- `SimBenchmark` publish time reduced proportionally to dirty-chunk ratio
- Deterministic replay unchanged (seed → same snapshot sequence)