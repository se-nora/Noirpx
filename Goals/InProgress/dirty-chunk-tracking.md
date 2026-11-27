---
id: dirty-chunk-tracking
title: Dirty-chunk tracking in Simulation
status: inprogress
priority: 10
track: infra
depends: []
blocked-by: []
areas: [sim-engine]
---

## Why

First slice of `snapshot-incremental-unblock`. The simulation already has per-chunk `dirtyRect` and `lastTouchedTick` for sleep/wake logic. We need a lightweight `dirtyChunks: Set<ChunkKey>` that marks a chunk whenever any cell changes (material, heat, or entity interaction). This is the foundation for copy-on-write snapshots and incremental publishing. Lowest risk, highest value — enables all downstream work.

## Scope

- Add `dirtyChunks: Set<ChunkKey>` to `Simulation` (owned by worker thread)
- Mark chunk dirty in all mutation entry points:
  - `set(_:at:)` — material placement
  - `addThermal(_:at:)` / thermal diffusion writes
  - Particle deposit/move (creature/entity interactions that mutate cells)
  - Chunk creation (new chunk = dirty)
  - Chunk clearing (becomes empty = dirty)
- Clear `dirtyChunks` at end of tick after snapshot publish (handled by incremental bundle goal)
- No renderer changes, no snapshot format changes, no digest changes

## Acceptance

- `Simulation.dirtyChunks` is populated correctly during a tick
- Unit test: place sand in chunk A, water in chunk B → `dirtyChunks == {A, B}`
- Unit test: thermal diffusion across chunk boundary marks both chunks
- Unit test: particle deposit marks target chunk
- No regression in `SimulationTests` or `SimBenchmark`
- Deterministic replay unchanged (seed → same dirtyChunks sequence)