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

Delivered priority-driven residency on the merged StreamedWorld (no second
residency mechanism; the earlier CaveWorld-based separate system is
superseded, and the 1024 × 1024 descent is replaced by the stricter
16,384 × 32,768 streamed descent). StreamedWorld gains
`recenter`/`advance`/`stream(focus:visible:priorities:)` driven by
`ChunkPriority` with camera hysteresis (load gap 4, keep gap 5, priority
install cap 8; the existing focus path keeps cap 4 and all its constants).
Invalid input (`invalidVisibleRegion`, `visibleChunkNotCritical`) throws
before any change via a shared `checkedPlan`. Installs run critical, high,
then (gap, y, x); low/frozen chunks are never installed. Modified chunks
survive eviction; unmodified chunks regenerate bit-equal and are never
stored. Visibility is proven for camera edges 130..509 cells (incl. 509 × 235
phone landscape) and pinned by `testPriorityVisibilityInequalityHolds`.
`SimBenchmark --streaming-priority` runs the full 32,768-cell tracker-driven
descent: PASS, 0 missing visible/simulated ticks, peak 268 resident chunks,
0 stored, RSS growth 23-38 MiB of 128 (local Mac under load). New golden
`StreamedWorldPriorityReplayTests` 0xc79720c253ae1a08; existing goldens and
tests unedited; `replay-gate.sh` digit-ending hex extraction fixed (fails
closed). `checks.sh --quick`, goalq validate, simcore-layout and the macOS
Release build pass; `Simulation.swift` and app/host/renderer/save files are
unchanged.

Unverified: standalone `SimBenchmark --streaming-priority` / `--streaming`
binary stdout and exit codes (covered by unit tests and the shared `run()`
path in slow tests only; runner permission denied); macOS Release app launch
and clean close (runner permission denied; no app source changed); all
timings are local-Mac numbers under heavy load, not iPhone evidence; the
visibility guarantee does not hold below a 130-cell camera edge (clean
failure, stream catches up); the streamed world is not yet in the app.

Showcase exempt: headless simulation-core and benchmark change; the streamed
world is not wired into the app, so there is no visible or in-game behaviour
to capture.

Follow-ups: `world-streaming-prefetch-low-priority` (Planning, p24);
`chunk-streaming-cave-world-source` (Planning, p15; recommend drop unless
`world-continuous-descent` keeps Cave Run content). Host note:
`world-streaming-host-integration` should call the priority-driven step with
the renderer's tracker and viewport.