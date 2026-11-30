---
id: snapshot-incremental-2-cow-chunks
title: Copy-on-write ChunkSnapshot storage
status: inprogress
priority: 11
track: infra
depends: [snapshot-incremental-1-dirty-tracking]
blocked-by: []
areas: [sim-engine]
---

## Why

`ChunkSnapshot` currently stores `cells: [Material]` and `thermalStates: [ThermalCellState]` as value-type arrays (4096 elements each). Every snapshot copy allocates new arrays. With dirty-chunk tracking from SG-1, we can use copy-on-write: unchanged chunks share the same buffer; only dirty chunks allocate new buffers.

## Scope

**Files modified:**
- `Sources/SimulationCore/World/ChunkSnapshot.swift`
  - Replace `cells: [Material]` and `thermalStates: [ThermalCellState]` with copy-on-write wrappers
  - Implement `COWArray<Element>` using `ManagedBuffer<Element>` or class-backed buffer with `isKnownUniquelyReferenced`
  - `ChunkSnapshot` remains a value type: `Equatable, Sendable`
  - `init(position:cells:thermalStates:)` takes arrays and wraps them in COW buffers
  - Accessors (`cells`, `thermalStates`) return the underlying arrays (read-only for consumers)
  - Mutation: `Simulation.set()` and `setThermalState()` get unique copy via `isKnownUniquelyReferenced` before modifying

- `Sources/SimulationCore/Session/Simulation.swift`
  - `SimulationChunk.cells` and `thermalStates` become `COWArray<Material>` / `COWArray<ThermalCellState>` (or keep as arrays and wrap on snapshot creation)
  - In `simulation.snapshot` (line 206): create `ChunkSnapshot` using COW wrappers — dirty chunks get new buffers, clean chunks share
  - No change to `SimulationSnapshot.digest` — still hashes full logical world

**Thread safety:** `COWArray` uses Swift's `isKnownUniquelyReferenced` which is thread-safe for class-backed buffers. `ChunkSnapshot` is `Sendable` — concurrent reads of shared buffers are safe (immutable). Mutation only on simulation thread before snapshot publication.

**Digest invariance:** `SimulationSnapshot.digest` unchanged — hashes full logical world (all chunks, sorted). COW is storage optimization only.

**Memory bound:** 100-tick run with 5% dirty ratio shows < 10% of full-copy allocations (Instruments). Peak memory ≤ full-copy baseline.

## Acceptance

- `ChunkSnapshot` equality and `SimulationSnapshot.digest` unchanged for identical worlds
- Memory profile: 100-tick run with 5% dirty ratio shows < 10% of full-copy allocations
- `SnapshotDigestTests.testDigestInvariance` passes
- `ChunkSnapshot` remains `Equatable, Sendable` — no API break
- Existing tests pass; new test `CopyOnWriteChunkSnapshotTests`:
  - Two snapshots with no changes → `chunk.cells` buffers identical (`===`)
  - One cell change → only that chunk's buffer is new instance
  - Concurrent reads from multiple threads (simulated) → no crashes, data consistent