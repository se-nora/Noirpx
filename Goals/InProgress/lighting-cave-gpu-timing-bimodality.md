---
id: lighting-cave-gpu-timing-bimodality
title: Explain the bimodal cave GPU lighting timings
status: inprogress
priority: 1
complexity: 3
track: infra
depends: [lighting-tile-light-culling]
blocked-by: []
areas: [rendering]
group: ""
runner: claude
---

## Why

Cave GPU lighting-kernel samples cluster at ~6 and ~11 ms in every benchmark
variant, including the all-lights seam and 32 x 4 threadgroups (PLAN.md
"Lighting pass baseline"). As a result it cannot be established whether tile
lists cost up to ~0.9 ms more than the old all-lights kernel in the cave, and
cave-scene performance gates cannot be read.

## Scope

Extend `LightingBenchmarkTests` to record per-sample GPU times
(`GPUStartTime`/`GPUEndTime`) and print sorted samples or a histogram.
Interleave a test-only copy of the all-lights kernel with the shipping kernel.
Vary the dispatch pattern (consecutive vs interleaved, with and without no-ray
dispatches between) and record load and, if obtainable without new
dependencies or privileges, GPU clock/power state. No shipping code change.

## Acceptance

- The benchmark prints every cave GPU sample for each variant, with 1-minute
  load at start and end.
- PLAN.md states the cause of the two clusters, backed by a variant that
  removes or reproduces them. If no cause is found, it lists the hypotheses
  tested and the result of each.
- PLAN.md states whether the tile-list kernel is slower than the all-lights
  kernel in the cave when both are measured in the same cluster in the same
  run, with the difference in ms.

## Result
