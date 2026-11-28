---
id: sim-allocation-free-tick
title: Allocation-free simulation tick
status: planning
priority: 50
track: perf
depends: [sim-benchmark-harness, copy-on-write-chunks]
blocked-by: []
areas: [sim-engine, sim-rules]
---

## Why
PO: *"Optimizations to remove blockers are okay."* Hot loop allocates arrays, closures, dictionaries per cell per tick. `SimBenchmark` shows 2-40µs but Debug builds are 10-100× worse. Allocation-free tick is prerequisite for iPhone 60Hz and `sim-parallel-chunks` (no GC pauses on worker).

## Scope
- Pre-allocated `ChunkScratch` buffers per worker
- `UnsafeMutableBufferPointer` for cell arrays
- Inline RNG (SplitMix64)
- Remove per-cell closures → `switch` on material ID
- `ChunkMap` → flat array with free-list
- `CommandQueue` ring buffer
- Profile with `SimBenchmark` Release

## Acceptance
- [ ] `cave_run` benchmark: 0 allocations/tick in Instruments (Release)
- [ ] P95 tick ≤ 5µs (current 2.7µs) — no regression
- [ ] All `SimulationCoreTests` pass determinism replay
- [ ] `sim-parallel-chunks` can start without GC risk