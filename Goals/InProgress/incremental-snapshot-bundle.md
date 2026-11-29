---
id: incremental-snapshot-bundle
title: Incremental SnapshotBundle publish (dirty chunks + removed + validity set)
status: inprogress
priority: 10
track: infra
depends: [copy-on-write-chunks]
blocked-by: []
areas: [sim-engine]
---

## Why

Third slice of `snapshot-incremental-unblock`. With dirty-chunk tracking and copy-on-write chunks in place, the worker thread can now build and publish an `IncrementalSnapshot` containing only changed chunks, removed chunks, and the full validity set. This reduces publish payload and enables the renderer to merge incrementally.

## Scope

- New type `IncrementalSnapshot` in `Sources/SimulationCore/Session/`:
  ```swift
  public struct IncrementalSnapshot: Sendable {
      public let dirty: [ChunkSnapshot]           // sorted by (chunkY, chunkX)
      public let removed: Set<ChunkPosition>
      public let allKeys: Set<ChunkPosition>      // validity set for renderer
  }
  ```
- `Simulation` gains `incrementalSnapshot` computed property that builds the above from `dirtyChunks`, `removedChunksThisTick`, and `publishedChunks` cache
- `SnapshotBundle` gains `incrementalSnapshot: IncrementalSnapshot?` field (optional for backward compat)
- `SnapshotBundle.fromIncremental()` initializer builds bundle with incremental field; `snapshot` field remains full for digest verification
- `SimulationWorker` publishes `SnapshotBundle.fromIncremental(...)` each tick
- Clear `dirtyChunks` and `removedChunksThisTick` after building incremental snapshot
- No renderer changes yet — renderer falls back to full `snapshot` field

## Acceptance

- `IncrementalSnapshot` built each tick with correct dirty/removed/allKeys
- Unit test: deallocated chunk appears in `removed` set
- Unit test: `dirty` array sorted by (chunkY, chunkX) for deterministic order
- Unit test: `allKeys` == set of all active chunk positions after tick
- `SnapshotDigestTests.testDigestInvariance` passes — `bundle.snapshot.digest` unchanged
- `IncrementalSnapshotTests.testDirtyRatioCaveRun` ≤ 5%, `testDirtyRatioSandAvalanche` ≤ 5%
- Deterministic replay unchanged (seed → same incremental snapshot sequence)