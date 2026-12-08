---
id: docs-snapshots-digest-incremental
title: Document the incremental snapshot contract in the snapshot interface doc
status: inprogress
priority: 45
complexity: 2
track: cleanup
depends: [snapshot-incremental-6-perf-tests]
blocked-by: []
areas: [docs-interfaces]
---

## Why

`docs/interfaces/snapshots-digest.md` still says "There are no deltas or dirty
notifications". PLAN.md's dated "Current state" header still says the renderer
rebuilds a viewport texture from a full snapshot every frame. Both
contradict the live incremental publication (`IncrementalSnapshot`,
`takeDirtyChunks` / `takeRemovedChunks`, the chunk atlas). A reader trusting
either would design against an outdated contract.

## Scope

- Docs only, no code. Rewrite the affected section of
  `docs/interfaces/snapshots-digest.md` as the current contract.
  - Cover `IncrementalSnapshot.dirty` / `removed` / `allKeys`, (y, x) ordering,
    and the snapshot then incremental then drain call order.
  - Explain that the first `snapshot` call per tick is the full copy, and that
    the digest does not depend on the incremental path.
  - Point to `IncrementalSnapshotTests` and `SimBenchmark --incremental`.
- Update PLAN.md's "Current state" renderer sentence to the incremental atlas
  path.
- Blueprint style: present tense, no timeline words.

## Acceptance

- `grep -n "no deltas" docs/interfaces/snapshots-digest.md` returns nothing.
- The doc describes the call order and the three `IncrementalSnapshot` fields,
  and each statement matches `Sources/SimulationCore`.
- PLAN.md "Current state" no longer says the renderer rebuilds from a full
  snapshot every frame.

## Result

Written at delivery.
