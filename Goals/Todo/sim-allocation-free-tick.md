---
id: sim-allocation-free-tick
title: Allocation-free simulation tick
status: todo
priority: 50
complexity: 7
track: perf
depends: [sim-scratch-buffers, sim-destinations-in-scratch, sim-thermal-transfers-inline, sim-explosion-queue-ring, sim-chunk-row-bands-prealloc]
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
- Pre-allocated chunk row-band structures (→ `sim-chunk-row-bands-prealloc`)
- `UnsafeMutableBufferPointer` for cell arrays (handled in `sim-scratch-buffers`)
- `CommandQueue` ring buffer (separate goal, not in this decomposition)
- Profile with `SimBenchmark` Release

## Acceptance
- [ ] Zero-heap-allocation Release test: no heap allocations across ≥600 `advance()` ticks of seeded `cave_run` (`swift test --parallel -c release`, malloc counter).
- [ ] `cave_run` benchmark P95 tick ≤ 3.5µs (current 2.7µs); P50/P95/MAX recorded in PLAN.md.
- [ ] All `SimulationCoreTests` pass determinism replay unchanged.
- [ ] `sim-parallel-chunks` can start without GC risk.
- [ ] One-time local Instruments Allocations run of SimBenchmark `cave_run` (Release): 0 allocations attributed to `Simulation.advance()`; recorded in Result.

## Result
Refined into 5 dispatchable sub-goals:
1. `sim-scratch-buffers` — ChunkScratch pre-allocated buffers (sim-engine)
2. `sim-destinations-in-scratch` — Destination arrays into scratch (sim-rules)
3. `sim-thermal-transfers-inline` — Inline thermal transfer buffers (sim-engine)
4. `sim-explosion-queue-ring` — Ring buffer for explosions (sim-engine)
4. `sim-chunk-row-bands-prealloc` — Pre-allocated row-band structures (sim-engine)