---
id: on-demand-chunk-loading
title: On-demand chunk load/store via ChunkRegion
status: inprogress
priority: 25
track: perf
depends: [chunk-priority-tracker]
blocked-by: []
areas: [world, streaming]
runner: claude
---

## Why

PO direction: *"Update fat chunks only on demand."* The current world materializes all chunks in `activeChunks` upfront. For a Noita-scale vertical descent, chunks must be loaded when the camera approaches and unloaded when it recedes, with player modifications surviving unload/reload cycles.

## Scope

- `ChunkRegion` gains `loadMissing(into:)` and `storeModified(from:)` methods (or equivalent protocol) to materialize/dematerialize chunks on demand.
- `SimulationWorker` integrates loading: when a chunk enters `activeChunks` with `.critical` or `.high` priority, it is generated (world-gen) or restored from persistent storage.
- Distant `.low`/`.frozen` chunks not in memory are implicit empty until needed.
- Player-modified chunks are persisted (serialized) on unload; regenerated identically on return if unmodified.
- World-generation chunks: 512 × 512 cells, deterministic from run seed + chunk coordinates (independent of visit order).
- Unit tests: load/store round-trip, regeneration determinism, modification persistence.

Out of scope: priority-gated tick (see `priority-banded-simulation`), parallel band processing (see `parallel-priority-bands`), full world scale beyond 1024×1024 (see `world-streaming`).

## Acceptance

- [ ] Chunks load when camera approaches within critical/high distance.
- [ ] Chunks unload when camera recedes beyond low/frozen threshold.
- [ ] Modified chunks survive unload/reload; unmodified chunks regenerate identically.
- [ ] Resident memory stays bounded under 1024×1024 benchmark descent.
- [ ] `goalq.py validate` passes.
- [ ] MARKETING_VERSION minor bump (app sources touched: SimulationWorker.swift, SimulationCore).

## Result

Written at delivery: merge summary and unverified dimensions.