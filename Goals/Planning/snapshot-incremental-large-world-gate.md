---
id: snapshot-incremental-large-world-gate
title: Binding dirty/live and precision gates on a large-world benchmark scene
status: planning
priority: 40
track: perf
depends: [snapshot-incremental-6-perf-tests]
blocked-by: []
areas: [sim-engine]
---

## Why

The incremental snapshot gates run on two small benchmark worlds. `cave_run`
has about 8 live chunks, and `sand_avalanche` about 27. With so few chunks, the
dirty/active ratio can't fail in `cave_run` and says little about a big world.
PLAN.md treats a big living world as the priority. The gate that matters is the
dirty/live ratio and dirty-tracking precision on a world with many live chunks.

## Scope

- Add a 1024×512-class benchmark scene (reuse the `world-scale-baseline`
  setup) that conforms to `IncrementalPublishingScene`.
- Gate the dirty/live ratio (`incrementalSnapshot.allKeys.count`) and the
  spurious-dirty fraction there. Choose the thresholds from measured data and
  record them.
- Keep the default-tier budget under 3 s per test. A longer run goes in the
  slow tier.

## Acceptance

- Large-world scene in `SimBenchmark --incremental` output with the same keys as
  the existing scenes.
- Binding dirty/live P95 and precision gates (gateBinding true), with
  deterministic seeds and no wall-clock assertions.
- PLAN.md Baselines records the large-world numbers as local, not device.

## Result

Written at delivery.
