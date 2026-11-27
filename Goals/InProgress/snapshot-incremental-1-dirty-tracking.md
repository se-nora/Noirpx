---
id: snapshot-incremental-1-dirty-tracking
title: Add dirty-chunk tracking to Simulation
status: inprogress
priority: 10
track: infra
depends: []
blocked-by: []
areas: [sim-engine]
---

## Why

Current `Simulation` has per-chunk `dirtyRect` (scan optimization) but no set of chunks touched this tick. Every tick `Simulation.snapshot` iterates all chunks and copies all 4096 cells. A `dirtyChunks: Set<ChunkPosition>` enables copy-on-write by identifying which chunks changed.

## Scope

**Files modified:**
- `Sources/SimulationCore/Session/Simulation.swift`
  - Add `private var dirtyChunks: Set<ChunkPosition> = []` to `Simulation`
  - In `markDirty(at:)` (line ~755): after expanding `dirtyRect`, add `dirtyChunks.insert(chunkPos)`
  - In `markDirtyEdgeNeighbor`: add `dirtyChunks.insert(neighborChunkPos)`
  - In `advance()` end-of-tick sleep logic (lines ~638-662): when a chunk goes to sleep (`dirtyRect = nil`), also `dirtyChunks.remove(chunkPos)`
  - Add `func takeDirtyChunks() -> Set<ChunkPosition>` that returns `dirtyChunks` and clears it (called by publisher)
  - Ensure `dirtyChunks` is cleared after publish (consumer side) or at start of next tick

**Thread safety:** `dirtyChunks` mutated only on simulation thread during `advance()`. Publisher (worker thread) reads/clears via `takeDirtyChunks()` — single-threaded access pattern (simulation thread owns mutation, worker thread calls `takeDirtyChunks` from `SimulationWorker` which runs on simulation thread context). No `DispatchQueue`, no locks needed beyond existing.

**No new public API** — internal only. `SimulationSnapshot` unchanged at this stage (still full copy in SG-1).

## Acceptance

- `Simulation` has `dirtyChunks: Set<ChunkPosition>` tracking all chunks with any cell mutation (material, thermal, entity)
- `markDirty(at:)` and `markDirtyEdgeNeighbor` insert into `dirtyChunks`
- End-of-tick sleep removes sleeping chunks from `dirtyChunks`
- `takeDirtyChunks()` returns current set and clears it atomically
- No test failures in existing suite (`swift test --parallel -c release`)
- New unit test `DirtyChunkTrackingTests`:
  - Single cell change → exactly 1 chunk in `takeDirtyChunks()`
  - Edge neighbor change → both chunks dirty
  - Chunk sleep → removed from dirty set
  - No changes → empty set returned