---
id: snapshot-dirty-residual-attribution
title: Refresh the unchanged-chunk publication figures and cover the heat rewrite
status: todo
priority: 45
complexity: 2
epic: performance
depends: [snapshot-dirty-precision]
blocked-by: []
areas: [tests-infra]
runner: claude
refinement-costs: 6.14
refinement-costs-architect: 2.49
refinement-costs-manager: 3.22
refinement-costs-po: 0.43
---

## Why

PLAN.md's incremental snapshot figures (performance budgets pillar) describe
code that no longer exists. The 0.3-2.1% of unchanged published chunks on
`sand_avalanche` was measured on the scan schedule, which
`sim-retire-scan-schedule` (0.410.0) removed; the scene now runs the phased
schedule. Writing the same non-zero heat through `set()` is also untested.

Read from the code at refinement, nothing run:

- `sand_avalanche` holds only sand with zero heat and has no brush. Any
  unchanged chunk left there is probably sand passing through: a grain leaves
  and an identical one enters in the same tick, which a write-side gate cannot
  see.
- A held brush repainting a moving cell can also publish an unchanged chunk
  (`Simulation.writeBrushCell`). No benchmark scene exercises it.

No fix is planned: at about 0.3 chunks per tick on the old figures, against a
10% gate, one would not pay for itself.

## Scope

- Re-measure with the existing slow tier of `IncrementalSnapshotTests`:
  `sand_avalanche` seeds 1001, 42, 123, 999 and `cave_run` seeds 42, 123,
  including the publish and draw proxy report tests.
- PLAN.md: update the `SimBenchmark --incremental` baseline row, the snapshot
  precision text after it, the dirty-precision milestone paragraph ("max 2.09%")
  and the open decision "Dirty tracking over-reports".
- `Tests/SimulationCoreTests/IncrementalSnapshotTests.swift`: correct comments
  that quote the old figures, and add the heat rewrite test. The cell it
  rewrites must have zero motion, because `set()` clears motion and that is a
  real change.

Non-goals: attributing chunks by cause (no probe), counting velocity-only or
remainder-only changes, any change under `Sources/`, gates, ratchets (the 15%
one stays even if P95 has fallen), seeds, scene scripts or the definition of
spurious, and the 1024x512 scene
(`snapshot-incremental-large-world-gate`).

Stop rule: if a gate or ratchet fails on the re-measure, or the heat test shows
a publication, report BLOCKED with the numbers. Do not fix it here.

Showcase: exempt (tests and docs only).

## Acceptance

- `NOIRPX_SLOW_TESTS=1 swift test -c release --scratch-path .build --filter
  IncrementalSnapshotTests` passes with no threshold changed.
- PLAN.md gives the phased-schedule results, labelled local Release with the
  date: spurious/comparable dirty chunks and dirty/active P95 for
  `sand_avalanche` seeds 1001, 42, 123 and 999, and spurious chunks for
  `cave_run` seeds 42 and 123. Every other figure in the baseline row is
  re-measured or labelled as a scan-schedule figure.
- PLAN.md says that remaining unchanged chunks have no measured cause and no
  fix is planned, and why; pass-through sand and held-brush repaint are labelled
  as read from the code, not measured.
- No comment in `IncrementalSnapshotTests.swift` presents a scan-schedule figure
  as current.
- A new default-tier test writes a cell again with the same non-zero heat
  through `set()` and finds nothing in `takeDirtyChunks()` or
  `incrementalSnapshot` dirty chunks.
- `git diff main --stat` shows no file under `Sources/`.

## Result

Written at delivery.
