---
id: snapshot-incremental-4-bundle-publication
title: Incremental SnapshotBundle publication
status: inprogress
priority: 13
track: infra
depends: [snapshot-incremental-3-incremental-snapshot]
blocked-by: []
areas: [sim-engine]
---

## Why

`SnapshotBundle.from()` currently reads `SimulationSnapshot` with full chunks array. With incremental snapshot format (SG-3), the bundle must carry the incremental chunks plus `fullChunkKeys` for the renderer. The worker thread publishes the bundle and clears dirty chunks.

## Scope

**Files modified:**
- `AppleHost/SnapshotBundle.swift`
  - Change `public let snapshot: SimulationSnapshot` to carry incremental `SimulationSnapshot` (already has `IncrementalChunks`)
  - No other fields changed — `SnapshotBundle` still contains character, creatures, flask, health, etc.
  - Update `static func from(...)` to:
    - Read `run.simulation.snapshot` (now incremental)
    - Construct `SnapshotBundle` with that snapshot
    - Call `run.simulation.clearDirtyChunks()` (or `takeDirtyChunks()` already clears) after reading
  - Ensure `SnapshotBundle` remains `Sendable`

- `AppleHost/SimulationWorker.swift`
  - In tick loop (line ~363): after `let bundle = SnapshotBundle.from(...)`, the dirty chunks are already cleared by `from()`
  - `DoubleBuffer<SnapshotBundle>` write path unchanged — still sends full `SnapshotBundle` value (now with incremental snapshot inside)

**Thread safety:** `SimulationWorker` runs on simulation thread. `SnapshotBundle.from()` called on simulation thread. `DoubleBuffer.write()` uses `os_unfair_lock` — minimal overhead. Main thread reads front buffer.

**No new public API** — internal to worker thread.

## Acceptance

- `SimulationWorker` tick loop: publish time (P95) ≤ 2 ms in Release `cave_run` benchmark (worker-thread `SnapshotBundle` construction only)
- `SnapshotBundle` round-trip (worker write → main read) preserves `IncrementalChunks.dirty` and `fullKeys`
- `swift test -c release` passes
- `SimulationWorker` does not accumulate dirty chunks across ticks (verified by `DirtyChunkTrackingTests`)
- No increase in `SnapshotBundle` memory footprint vs. baseline