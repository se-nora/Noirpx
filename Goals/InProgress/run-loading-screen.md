---
id: run-loading-screen
title: Show the loading screen only while a run is being generated
status: inprogress
priority: 1
complexity: 3
track: noita
depends: [main-menu-title-screen, loading-screen-ingame]
blocked-by: []
areas: [app-host, ui]
---

## Why

On `main` after `main-menu-title-screen`, launching the app gets stuck on
"Generating world… 0 / 4 (0%)". `GameModel.init()` still set
`loadingProgress` from when launch started a run on its own, but launch
now stops at `.title` without starting a run. `MetalRenderer.draw` checks
for the loading screen (`renderFrame == nil && loadingProgress != nil`)
before the title-screen `drawHUDOnly` path, and `loadingProgress` was only
cleared by a run's first valid frame, so the title screen never appeared.

Starting a run also showed no loading screen at all: `newRun()` and
`restart()` cleared `loadingProgress` and latched `hasPublishedFirstFrame`.

## Scope

- No loading screen at launch; the app opens on the title screen.
- `newRun` (title start, seed entry, daily run, N), `restart` (R) and
  `loadRun` show the loading screen as soon as they are requested. World
  generation progress from `CaveRun` drives it, and a save load shows
  "Loading save…".
- The screen is dismissed only by the bundle of the run that was requested.
  `SimulationWorker.enqueueRunStart(_:)` returns a request number, the
  worker increments `runStartsApplied()` after processing the command and
  writing the baseline bundle, and `GameModel.update` ignores the front
  buffer until the counter catches up. A previous run's frame left in the
  buffer (e.g. after returning to title) cannot dismiss it.
- `MetalRenderer` draws the loading screen whenever `loadingProgress` is
  set while on `.playing`, regardless of `renderFrame`.
- A failed save load and `returnToTitle()` clear the loading state.
- Non-goals: loading screen for `nextLevel` / `exitSanctuary` level
  transitions.

## Acceptance

- [x] App launches to the title screen with no loading screen
- [x] Starting a new run shows the loading screen with world-gen progress
      until the run's first frame
- [x] A stale frame from the previous run does not dismiss the loading screen
- [x] Load failure / return to title never leaves the loading screen stuck
- [x] Tests in `GameModelTitleScreenTests`: no loading screen at launch,
      shown during a new run and dismissed by that run's own bundle, not
      dismissed by the previous run's frame
- [ ] `swift test --parallel -c release` passes
- [ ] Xcode macOS Debug build succeeds and the app launches to the title screen

## Result

Implemented on `agent/run-loading-screen`: changes to
`AppleHost/GameModel.swift`, `AppleHost/SimulationWorker.swift`,
`AppleHost/MetalRenderer.swift` and regression tests in
`AppleHostTests/GameModelTitleScreenTests.swift`. Verified manually by Nora
on macOS: the app launches to the title screen and starting a run shows the
loading screen until the world appears. `swift test` and the macOS Debug build
run in `merge-goal.sh --checks full`. Not verified: iOS, and the R-restart
flash of the loading screen.
