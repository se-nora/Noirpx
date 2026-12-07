---
id: world-streaming-host-verification
title: Run and capture the streamed run in the app
status: planning
priority: 12
complexity: 3
track: noita
depends: [world-streaming-host-integration]
blocked-by: []
areas: [host, simulation-worker]
---

## Why
`world-streaming-host-integration` was delivered with its in-app behaviour
unverified: the AppleHost `xcodebuild test` runner hung before connecting, and
a Release app launched by PID never exposed a window to `screenctl`
(ScreenCaptureKit -3811 / "no window"). The host half of the residency-mask
criterion, the `ChunkAtlasTests` additions, the worker/GameModel/settings tests,
the visual criteria and the on-screen unloaded fill have never been executed.

## Scope
Run the existing tests and do the visual check; add no features. Fix only
defects those runs expose, in the smallest change. Needs an environment where
the xcodebuild test runner connects and `screenctl` can see and capture a
Release window; if that is still missing the goal is BLOCKED, not retried.

## Acceptance
- `xcodebuild test -only-testing:AppleHostTests/StreamedRunHostTests
  -only-testing:AppleHostTests/ChunkAtlasTests
  -only-testing:AppleHostTests/SettingsStoreTests
  -only-testing:AppleHostTests/GameModelTitleScreenTests` executes and passes,
  with the "Executed N tests, 0 failures" line quoted.
- macOS Release screenshots recorded with `goalq.py visual`: (a) a default
  launch shows a Cave Run; (b) `-noirpx.settings.debug.streamedRun spawn` shows
  the spawn pad; (c) `corridor:2048` shows the character more than 1,536 cells
  down the guide corridor; (d) `gallery:0`, two captures 3 s apart, shows the
  camera following. No dark-magenta unloaded hole in (b) to (d).
- One capture shows the unloaded fill on a deliberately missing chunk, made
  without committing a temporary change.
- Debug-panel tick, publish and `frameWorkUs` values quoted, labelled local Mac
  only; the visible-only discovery scan cost is judged from them.
- Every app instance started is stopped and confirmed gone.
