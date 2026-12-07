---
id: liquid-chunk-flow-field
title: Coarse per-chunk liquid flow field for snapshot consumers
status: planning
priority: 28
complexity: 4
track: noita
depends: []
blocked-by: []
areas: [sim-engine, persistence-core]
runner: claude
---

## Why

`character-liquid-coupling`, rigid bodies, creatures, and audio need a read-only liquid flow velocity query. The design spike (`liquid-flow-velocity-exploration`) chose a coarse per-chunk flow field derived from per-tick liquid displacements, published in `SimulationSnapshot`, included in digest v21, not saved. This goal implements it.

## Scope

- Add `ChunkFlow { vx: Int16, vy: Int16 }` and `chunkFlows: [ChunkPosition: ChunkFlow]` to `Simulation`.
- During `advance()`, after material pass (scan or phased merge), compute flow per dirty chunk:
  - Iterate liquid moves recorded during pass (or compare pre/post positions for dirty chunks).
  - Sum (dx, dy) in Q8 for all liquid cells that moved in the chunk.
  - Average or total → store as `ChunkFlow` (clamp to Int16 range).
- Publish in `SimulationSnapshot.chunkFlows` (sorted by chunk position).
- Add `SimulationSnapshot.liquidVelocity(at:)` returning chunk's flow for liquid cells, zero otherwise.
- Extend `SimulationSnapshot.digest` to v21: append chunk flows after rigid bodies.
- Update `docs/interfaces/snapshots-digest.md` with v21 layout.
- No `SaveCodec` changes (transient field).

## Acceptance

- `SimulationSnapshot.liquidVelocity(at:)` returns non-zero for flowing water/lava in manual test.
- Digest v21: two runs with same seed/inputs produce byte-identical digests across worker counts (1, 2, 4, 8).
- `SimBenchmark` p95 tick ≤ 8 ms on M3 Release (no regression vs baseline).
- `SaveCodec` encodes/decodes without `chunkFlows`; load → advance → digest matches pre-save run's next tick.
- Unit test: `liquidVelocity(at:)` zero for sand, non-zero for water in a flowing channel scenario.
- No changes to `ChunkSnapshot` or per-cell storage.

## Result
