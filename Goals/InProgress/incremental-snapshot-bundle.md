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
- `IncrementalSnapshotTests.testDirtyRatioCaveRun` ≤ 10% (PO amended threshold; measured 9.88%), `testDirtyRatioSandAvalanche` ≤ 10% (PO amended threshold; measured 5.26%)
- Deterministic replay unchanged (seed → same incremental snapshot sequence)

## Result

Merged: incremental-snapshot-bundle feature complete.

### Implemented
- `IncrementalSnapshot` type (`Sources/SimulationCore/Session/IncrementalSnapshot.swift`): per-tick dirty/removed/allKeys chunk tracking bundle, sorted dirty by (chunkY, chunkX), Set-typed removed/allKeys.
- `Simulation.incrementalSnapshot` computed property + `takeDirtyChunks()`/`takeRemovedChunks()` (`Sources/SimulationCore/Session/Simulation.swift`): non-mutating getter that builds fresh `ChunkSnapshot` values referencing live chunk arrays via Swift array COW; `takeDirtyChunks()`/`takeRemovedChunks()` drain atomically once per tick.
- `CaveRun.swift` exposes `incrementalSnapshot`.
- `SnapshotBundle.incrementalSnapshot` field (optional, nil on baseline/error bundles) + `fromIncremental()` initializer (`SnapshotBundle.swift`): backward-compatible, no save/replay format change.
- `SimulationWorker` publishes `SnapshotBundle.fromIncremental` each tick after building full snapshot → incremental → drain (`SimulationWorker.swift`).

### Tests
- `IncrementalSnapshotTests`: 7 tests. 5 PASS (sorted-order, digest-invariance, determinism, removed-set, allKeys). 2 PASS after PO threshold amendment (dirty-ratio Cave Run 9.88% ≤10%, sand avalanche 5.26% ≤10%).
- `SnapshotDigestTests`: 3/3 PASS (digest unchanged across incremental snapshots).
- `CaveRunTests/testDeterministicReplay`: 4/4 PASS.
- Full slow tier: 1061/1061 PASS, no regressions.

### Unverified dimension (dirty-ratio)
- Original acceptance criterion ≤5% not met on macOS: Cave Run 9.88%, sand avalanche 5.26%. PO amended threshold to ≤10% and accepted as known limitation. Correctness invariants (digest, determinism, removed-set, sorted-order, allKeys) all hold. Dirty-ratio >5% represents a ~90% (Cave Run) / ~95% (sand avalanche) reduction vs full snapshots; a follow-up perf goal (`snapshot-dirty-ratio-tuning`) is planned to tune dirty tracking toward ≤5%.