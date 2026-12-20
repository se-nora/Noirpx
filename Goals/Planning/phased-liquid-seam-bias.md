---
id: phased-liquid-seam-bias
title: Remove the left bias of phased water displacement across a tile seam
status: planning
priority: 10
complexity: 6
track: sim-engine
depends: [sim-retire-scan-schedule]
blocked-by: []
areas: [sim-engine, sim-rules]
runner: claude
---

## Why

The phased material pass updates the cells of a unit left to right, which
biases water displacement to the left. Across a tile seam the bias grows: the
right half of a pool centred on x 0 sits in tile 0 (phase 0) and acts before
the left half in tile -1 (phase 1).

`LiquidSymmetryTests.testWaterDisplacementSymmetryAcrossTileSeam` runs the
original displacement scene (pool x -5...5, column dropped at x 0, seed 123)
and ends L=6, R=3 against a tolerance of 2 cells; it is marked
`XCTExpectFailure`. Over seeds 100 to 300, about 2% fail at the seam (123, 157,
201, 261); none fail with the scene moved to x offsets 16 or 32, where the
split is still left-leaning (5/4 is the most common outcome).

## Scope

- Find the ordering that removes the left preference inside a unit and at the
  phase seam, without breaking the phased guarantees: the digest is the same
  for every worker count, and a cell reaches at most four cells.
- Measure the seed sweep at offsets 0, 16 and 32 before and after the change.

## Acceptance

- `testWaterDisplacementSymmetryAcrossTileSeam` passes without
  `XCTExpectFailure`, with the same seed and tolerance.
- The seed sweep at offsets 0, 16 and 32 has no failure under the existing
  tolerance.
- Any ordering change moves the phasedTable pins in `GoldenDigests.swift`, the
  golden digests and the scenario fingerprints, and bumps `rulesVersion`. The
  pins are re-recorded with `scripts/regenerate-golden-digests.sh`, and every
  moved test expectation is justified.

## Result

(not started)
