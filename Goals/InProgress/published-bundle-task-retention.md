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

The publish callback no longer queues a main-actor task per bundle. It copies
tick, camera events, target centre, zoom and run generation into the
lock-protected camera queue on the publishing thread and captures neither the
model nor the bundle.

`PublishedBundleRetentionTests` carries the proof: 300 ticks at 1343 x 767
without yielding leave 0 published bundles alive, the model is freed, and
camera events drain in publish order per run generation. Against the old
callback all 3 tests failed (26 bundles live at tick 25, 51 at tick 50; model
not freed). That red run was made once, during implementation; repeating it on
a `main` worktree was denied by the pass's permissions.

Footprint, `scripts/footprint-run.py`, Release, headless, 420 s, 43 samples per
run, all `playing`, 2026-12-14 (bytes, current / lifetime peak):

| Run | Seed | Material | Start | Minute 7 | Max current / max peak | Load 1 min, start to end |
| --- | --- | --- | --- | --- | --- | --- |
| cave | 42 | water | 334,513,112 / 334,513,112 | 282,772,440 / 347,276,248 | 347,243,480 / 347,276,248 | 23 to 76 |
| streamed | 2150804894154488231 | sand | 247,055,272 / 247,071,656 | 216,597,392 / 248,038,312 | 248,021,928 / 248,038,312 | 86 to 32 |

Both are under 2 GB, next to 37 GB current and 135 GB peak in the windowed
release run above. These runs do not show that the fix works: `main` without it
also stayed under 2 GB in the same script (see `memory-footprint-probe`). The
windowed runaway footprint has not been re-measured.

What each worker callback hands the main actor: `onCraftSettled` request and
delivered flag; progress `SimulationProgress`; `onSaveCompleted` request and
slot; `onSaveFailed` request, slot, message; `onLoadCompleted` request;
`onLoadFailed` request, slot, message, failure kind; `onSandboxFailed` scenario
id and message; `onBundlePublished` no main-actor hop. None hands over a bundle
or snapshot.

Unchanged: camera events of other run generations are not delivered but stay in
the queue (small values; acceptance 3 says "dropped", which was never literally
true). `Goals/Todo/camera-shake-visible.md` still describes the old asynchronous
enqueue.

No showcase scenario: a memory fix with no visible change.

Unverified: windowed play, camera shake on screen (the headless visual check is
recorded UNVERIFIED; its water drag changed only a few specks), iOS build and
devices. The retention probe detects a retained bundle value, not a retained
snapshot or render frame taken out of one.
