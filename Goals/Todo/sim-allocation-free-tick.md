---
id: sim-allocation-free-tick
title: Allocation-free simulation tick
status: todo
priority: 50
complexity: 7
epic: performance
depends: [sim-scratch-buffers, sim-destinations-in-scratch, sim-thermal-transfers-inline, sim-explosion-queue-ring]
blocked-by: []
areas: [sim-engine, sim-rules]
runner: claude
---

## Why
PO: *"Optimizations to remove blockers are okay."* Hot loop allocates arrays, closures, dictionaries per cell per tick. `SimBenchmark` shows 2-40µs but Debug builds are 10-100× worse. Allocation-free tick is prerequisite for iPhone 60Hz and `sim-parallel-chunks` (no GC pauses on worker).

## Scope
- Pre-allocated `ChunkScratch` buffers per worker (→ `sim-scratch-buffers`)
- Destination arrays written into scratch (→ `sim-destinations-in-scratch`)
- Inline thermal transfer buffers eliminating per-cell Dictionary (→ `sim-thermal-transfers-inline`)
- Ring buffer for pending explosions (→ `sim-explosion-queue-ring`)
- `UnsafeMutableBufferPointer` for cell arrays (handled in `sim-scratch-buffers`)
- `CommandQueue` ring buffer (separate goal, not in this decomposition)
- Profile with `SimBenchmark` Release

## Acceptance
- `SimBenchmark --allocations` (Release) prints `ALLOCS_PER_TICK_MAX=0` on the
  scan and phased-1 lines of sand_avalanche, water_oil_pool and fire_oil_burn.
  Phased-4 lines stay within the worker-dispatch excess recorded in PLAN.md's
  allocation baseline, or the Result shows it removed. The cave rows are
  recorded before and after, and every remaining cave allocation is named with
  its source (the cave ticks include `CaveRun` game logic).
- A test drives `Simulation.advance` directly (no SimBenchmark scene code inside
  the counted window), counts with the allocation meter, and asserts zero
  allocations across 600 seeded ticks of the three dense scenes under scan and
  phased 1; it runs in `scripts/checks.sh`.
- `scripts/replay-gate.sh` and `scripts/phased-replay-gate.sh` pass with no
  golden digest re-recorded; `SimBenchmark --digest` matches `main`.
- `SimBenchmark --phased` P50 tick is not worse than `main` on any scene (local
  Release numbers, both recorded in the Result; not iPhone evidence).

## Result
Refined into 5 dispatchable sub-goals:
1. `sim-scratch-buffers` — ChunkScratch pre-allocated buffers (sim-engine)
2. `sim-destinations-in-scratch` — Destination arrays into scratch (sim-rules)
3. `sim-thermal-transfers-inline` — Inline thermal transfer buffers (sim-engine)
4. `sim-explosion-queue-ring` — Ring buffer for explosions (sim-engine)