---
id: snapshot-dirty-precision
title: Tighten dirty-chunk marking and retire the sand_avalanche baseline ratchets
status: planning
priority: 20
track: perf
depends: [snapshot-incremental-6-perf-tests]
blocked-by: []
areas: [sim-engine]
---

## Why

Incremental snapshot publication only pays off when the dirty set names the
chunks that actually changed. `IncrementalSnapshotTests` measures
dirty-tracking precision. In the full 1000-tick `sand_avalanche` benchmark,
14.0–15.8% of comparable dirty chunks are spurious (seeds 1001, 42, 123, 999):
they are published dirty but equal the previous tick's chunk. The dirty/active
ratio P95 is 10.8% against the 5% target. Both values are held by baseline
ratchets in the slow tier (spurious 20%, active ratio 0.15). `cave_run` seed 123
measures 9.0% spurious against its 10% limit.

## Scope

- Find where clean chunks get marked dirty. Candidates are
  `markDirtyEdgeNeighbor` (`Simulation.swift`), wake-ups that leave no cell
  change, and end-of-tick sweeps.
- Only mark a chunk dirty when its published payload can change, or filter
  unchanged chunks before publication, without breaking digest invariance.
  The (c) reconstruction check in `IncrementalSnapshotTests` must stay at 100%.
- Out of scope: changing the spurious definition, the denominators, the seeds
  or the scene scripts.

## Acceptance

- Full `sand_avalanche` spurious fraction ≤ 10% on seeds 1001, 42, 123 and 999.
  `sandAvalancheDirtyPrecisionBaselineRatchetPercent` is removed and the scene
  gates at `dirtyPrecisionMaxSpuriousPercent`.
- The `sand_avalanche` active-ratio baseline ratchet (0.15) is lowered to the
  measured P95 rounded up to the next 0.05, or removed if P95 ≤ 0.05.
- Digest invariance stays at 100% in the default and slow tiers.
- PLAN.md's M3 bullet and Open-decisions entry are updated to the measured
  values.

## Result

Written at delivery.
