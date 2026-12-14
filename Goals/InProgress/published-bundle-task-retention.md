---
id: published-bundle-task-retention
title: Queued publish tasks stop holding every bundle and the model
status: inprogress
priority: 1
complexity: 3
track: perf
depends: []
blocked-by: []
areas: [app-host, tests-infra]
runner: claude
---

## Why

`GameModel.init` starts a main-actor `Task` for every bundle the simulation
worker publishes (`AppleHost/GameModel.swift` line 829,
`simulationWorker.onBundlePublished`); each task holds the whole `SnapshotBundle`
and a strong reference to the model until the main actor runs it, though the
only thing `handleBundlePublished` (line 912) reads is the render frame's camera
events, and it returns at once when there are none. Whenever the main actor
falls behind the worker, the queue of tasks, and every bundle with its own
copies of each dirty chunk's arrays, grows without bound.

This is the most likely cause of the app's runaway footprint, which
`snapshot-allocation-churn` (0.313.0) did not fix. A release build containing
that fix (`watchdog-cpu-bound-change` at ee6a6941, pid 12375, 2026-12-14, load
average 99) measured after about 7 minutes:

- `footprint`: 37 GB current, 135 GB lifetime peak.
- `vmmap` default malloc zone: 9.3 GB in 981,998 allocations (about 9.5 KB
  each) at the first sample, then 23-63 MB in about 115,000 allocations a
  minute later, with 27-37 GB left as fragmentation. `heap`: 124 MB live, mostly
  chunk-sized arrays (`ThermalCellState` 48 KB, `Int32` 20 KB, `UInt64` 18 KB).
- One bundle is about 9 MB in about 860 allocations, so the 9.3 GB sample is
  about 1,000 queued bundles (about 17 s of main-actor stall); the 135 GB peak
  is about 4 minutes of stall.
- The render path cannot be the store: `DoubleBuffer` keeps two slots
  (`AppleHost/DoubleBuffer.swift`) plus the worker's `previousSnapshot`.

The callback came in with `explosion-camera-shake` (0d9e1e03, 2026-12-10),
before the 84 GB report of 2026-12-13. The same growth hits hosted tests that
pump the worker without yielding: one dig-to-exit test with an app-sized
viewport reached 7 GB and its host was killed in a delivery gate of
`world-streaming-run-hud-map`.

## Scope

- `AppleHost/GameModel.swift`: stop queueing a main-actor task per bundle. The
  camera-event queue (`CameraEventQueue`, line 888) is already lock-protected
  and `@unchecked Sendable`, and `onBundlePublished` runs on the worker thread in
  publish order, so the worker-thread callback can extract
  `(tick, camera events, targetCenter, zoom, runGeneration)` itself and enqueue
  it directly, capturing neither the bundle nor `self`. Empty-event bundles
  enqueue nothing. Keep the single drain point `drainPendingCameraEvents(for:)`
  and FIFO order within a run generation.
- Verify nothing else depends on the main-actor hop (all `onBundlePublished`
  call sites are in `AppleHost/SimulationWorker.swift`), and that no other
  per-tick worker callback hands the main actor a bundle or snapshot.
- Non-goals: what the renderer, audio and HUD receive; the other worker
  callbacks' tasks (they carry small values); malloc tuning or returning
  freed pages to the system.

## Acceptance

1. A hosted test that pumps several hundred ticks with an app-sized viewport
   (for example 1343 x 767) and never yields keeps a bounded number of bundles
   alive (count of live `SnapshotBundle` instances or a weak-reference probe,
   stated in the test).
2. A `GameModel` nothing else references is freed while publish callbacks have
   fired (weak reference becomes nil).
3. Camera events still reach the renderer in publish order for the current run
   generation and events of other generations are dropped as before
   (existing `MetalRendererTests` camera-event tests pass unmodified), and the
   hosted tests pass.
4. Footprint: if `memory-footprint-probe` has merged, its 7-minute cave and
   streamed runs on a release build of this branch are recorded in `## Result`
   next to the numbers above, both under 2 GB. If it has not merged, `## Result`
   says the footprint is unmeasured and names the probe as the check.

## Result

Written at delivery.
