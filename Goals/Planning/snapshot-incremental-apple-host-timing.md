---
id: snapshot-incremental-apple-host-timing
title: Measure real MetalRenderer.draw and SnapshotBundle publish against the 2 ms budgets
status: planning
priority: 40
track: perf
depends: [snapshot-incremental-6-perf-tests]
blocked-by: []
areas: [renderer, app-host]
---

## Why

The 2 ms budgets for renderer draw and SnapshotBundle publication are
currently NOT VERIFIED. `SimBenchmark --incremental` reports only proxies: a
SimulationCore publish proxy, and a CPU rasterization proxy that leaves out
texture upload, `retainOnly`, the viewport composite, RenderGraph, Metal
encoding and the GPU. AppleHost is not a SwiftPM target, and `checks.sh` does
not run AppleHostTests.

## Scope

- Time `SnapshotBundle.from` on the worker thread in an AppleHost-side harness
  or test. Time `MetalRenderer.draw` per frame in the `cave_run` scene, split
  into CPU encode and GPU time.
- Optionally, move the incremental CPU raster work (dirty raster plus shimmer
  rescan) into one GamePresentation function. MetalRenderer and the SimBenchmark
  proxy would then share it, so the proxy cannot drift.
- Report numbers only, with no wall-clock build gate. Measurements are local
  Mac numbers. Device runs are up to the project owner.

## Acceptance

- Reproducible command that prints P50/P95/max for real draw and publish.
- PLAN.md Baselines records the measured values and states whether the 2 ms
  budgets hold locally.

## Result

Written at delivery.
