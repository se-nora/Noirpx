---
id: sim-thermal-transfers-inline
title: Inline thermal transfer buffers (eliminate dictionary)
status: todo
priority: 35
complexity: 4
track: perf
depends: [sim-scratch-buffers, sim-destinations-in-scratch]
blocked-by: []
areas: [sim-engine]
runner: claude
---

## Why
At `Simulation.swift:650`, each cell with thermal transfers builds a `Dictionary(uniqueKeysWithValues: action.thermalTransfers.map { ... })` — a per-cell heap allocation with hashing overhead. Max 4 transfers per cell (source→dest + up to 3 secondary). A fixed-capacity inline array in `ChunkScratch` with linear search replaces the dictionary.

## Scope
- Add thermal transfer buffer (capacity 4 per cell) to `ChunkScratch`.
- Replace `Dictionary(uniqueKeysWithValues: ...)` at `Simulation.swift:650` with inline array + linear search for deduplication.
- Apply thermal writes directly from the inline buffer without dictionary allocation.
- Preserve thermal transfer order and dedup semantics; digests identical.

## Acceptance
- Instruments (Release): 0 `Dictionary` allocations from thermal transfers per tick.
- All thermal behavior tests pass (fire→water→steam, lava→water, chain limits).
- Digest identical across all `SimBenchmark` scenes.
- P95 tick ≤ 3.5µs (baseline 2.7µs); P50/P95/MAX recorded in PLAN.md.

## Result