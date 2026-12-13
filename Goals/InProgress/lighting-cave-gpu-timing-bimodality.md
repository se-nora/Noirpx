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

The lighting benchmark prints every cave GPU sample per variant with the
1-minute load, and interleaves the shipping tile-list kernel with test-only
all-lights kernels. The cause of the two timing bands is not found; PLAN.md
"Lighting pass bimodality investigation" lists the hypotheses and results. In
the fast band, over 30 pairs of one run, tile-list minus an all-lights kernel
doing the same work is -0.010 ms (median). No shipping code changed. Showcase
scenario: none (benchmark and docs, no visible or behavioral change). The
visual check is a launch check only.

Unverified:

- GPU clock and power state (no public API; `powermetrics` needs root).
- The current harness has only run in the fast band, so the dispatch-pattern
  hypothesis stays open.
- No same-work comparison in the slow band. The only slow-band figure (+0.843 ms,
  2026-12-11, earlier harness) is against the historical kernel, which does no
  tint work, with the tile-list kernel dispatched first in every pair.
- The same-work fast-band figure comes from a single run, and pairing by band
  does not show that two dispatches ran at the same GPU clock.
- The effect of per-dispatch buffer allocation on the GPU clock.
- The build configuration of the 2026-12-11 run.
- Raw logs stay in the gitignored `.goal/`; PLAN.md keeps the summaries.
- Physical iPhone behavior.
