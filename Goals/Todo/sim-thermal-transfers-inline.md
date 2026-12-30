---
id: sim-thermal-transfers-inline
title: Inline thermal transfer buffers (eliminate dictionary)
status: todo
priority: 35
complexity: 4
epic: performance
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
- No `Dictionary` is built per cell from `thermalTransfers` anywhere in
  `Sources/SimulationCore`; the Result shows the grep and its empty output.
- `SimBenchmark --allocations` (Release) is run before and after on every scene
  and schedule it measures; both tables go into the Result. Allocations per tick
  drop on every scene with thermal transfers (the Result names them) on the scan
  and phased-1 lines, and rise on no scan or phased-1 line; phased-4 lines move
  by no more than the spread recorded in PLAN.md's allocation baseline.
- All thermal behavior tests pass (fire, water and steam; lava and water; chain
  limits).
- `scripts/replay-gate.sh` and `scripts/phased-replay-gate.sh` pass with no
  golden digest re-recorded; `SimBenchmark --digest` matches `main`.
- `SimBenchmark --phased` P50 tick is not worse than `main` on any scene (local
  Release numbers, both recorded in the Result; not iPhone evidence).
- No showcase scenario: pure performance change with identical output.

## Result