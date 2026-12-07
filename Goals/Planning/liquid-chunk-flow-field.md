---
id: liquid-chunk-flow-field
title: Coarse per-chunk liquid flow field for snapshot consumers
status: planning
priority: 28
complexity: 4
track: noita
depends: []
blocked-by: []
areas: [sim-engine]
runner: claude
---

## Why

`character-liquid-coupling`, rigid bodies, creatures, and audio need a read-only liquid flow velocity query. The design spike (`liquid-flow-velocity-exploration`) chose a coarse per-chunk flow field derived from per-tick liquid displacements, published in `SimulationSnapshot`, included in digest v21, not saved. This goal implements it.

## Scope

- Add `FlowVelocity { dx: Int16, dy: Int16 }` (Q8, cap 2048) and `chunkFlows: [ChunkPosition: FlowVelocity]` to `Simulation`.
- Add `Material.isLiquid: Bool` (canonical property for the 8 liquid materials).
- During `advance()`, after material pass (scan or phased merge), compute flow per dirty chunk:
  - **Recording mechanism**: At each move-application site (`set()` for horizontal/swap moves, `applyVerticalMove` for vertical moves) in both scan and phased passes, record the cell's displacement `(dx, dy)` in Q8 into a per-chunk accumulator (thread-local in phased, per-chunk arrays in scan).
  - **Aggregation**: Mean displacement of *moved liquid cells* in the chunk this tick, in Q8, clamped to Int16. (Sum of displacements ÷ count of moved liquid cells; if zero moved cells, no entry.)
  - **Map lifecycle**: Clear `chunkFlows` at the start of `advance()`. Only chunks with ≥1 moved liquid cell get an entry.
  - Phased: worker-local accumulators merged during serial `mergePhasedWorkers` (order-independent sums → worker-count digest independence per PLAN.md §408–410).
- Publish in `SimulationSnapshot.chunkFlows` (sorted by chunk position: chunkY then chunkX).
- Add `SimulationSnapshot.liquidVelocity(at:)` returning chunk's mean flow for liquid cells, zero otherwise.
- Extend `SimulationSnapshot.digest` to v21: append chunk flows after rigid bodies (hashed in sorted chunk order).
- Update `docs/interfaces/snapshots-digest.md` with v21 layout.
- No `SaveCodec` changes (transient field).

## Acceptance

- `SimulationSnapshot.liquidVelocity(at:)` returns non-zero for flowing water/lava in manual test.
- Mean displacement matches manual calculation in controlled scenario (e.g., 10 moving water cells in chunk with known displacements).
- Digest v21: two runs with same seed/inputs produce byte-identical digests across worker counts (1, 2, 4, 8).
- `SimBenchmark` p95 tick ≤ 8 ms on M3 Release (no regression vs baseline).
- `SaveCodec` encodes/decodes without `chunkFlows`; load → advance → digest matches pre-save run's next tick.
- Unit test: `liquidVelocity(at:)` zero for sand, non-zero for water in a flowing channel scenario.
- No changes to `ChunkSnapshot` or per-cell storage.

## Result
