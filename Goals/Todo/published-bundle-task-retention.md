---
id: published-bundle-task-retention
title: Queued publish tasks stop holding every bundle and the model
status: todo
priority: 25
complexity: 3
track: tooling
depends: []
blocked-by: []
areas: [app-host, tests-infra]
runner: claude
---

## Why

`GameModel.init` starts a main-actor `Task` for every bundle the simulation
worker publishes (`AppleHost/GameModel.swift` lines 823-828,
`simulationWorker.onBundlePublished`); each task holds the whole `SnapshotBundle`
and a strong reference to the model until the main actor runs it, though the
only thing `handleBundlePublished` (line 906) reads is the render frame's camera
events. The app runs the tasks every frame. A hosted test that pumps the worker
without yielding does not: with an app-sized viewport one dig-to-exit test
reached 7 GB and its host was killed in a delivery gate of
`world-streaming-run-hud-map`. That test now yields between ticks; the next long
synchronous test with a viewport would hit the same growth. Bounded memory in
tests keeps delivery gates stable.

## Scope

- `AppleHost/GameModel.swift`: stop queueing a main-actor task per bundle. The
  camera-event queue (`CameraEventQueue`, line 882) is already lock-protected
  and `@unchecked Sendable`, and `onBundlePublished` runs on the worker thread in
  publish order, so the worker-thread callback can extract
  `(tick, camera events, targetCenter, zoom, runGeneration)` itself and enqueue
  it directly, capturing neither the bundle nor `self`. Empty-event bundles
  enqueue nothing. Keep the single drain point `drainPendingCameraEvents(for:)`
  and FIFO order within a run generation.
- Verify nothing else depends on the main-actor hop (all `onBundlePublished`
  call sites are in `AppleHost/SimulationWorker.swift`).
- Non-goals: what the renderer, audio and HUD receive; the other worker
  callbacks' tasks (they carry small values).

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

## Result

Written at delivery.
