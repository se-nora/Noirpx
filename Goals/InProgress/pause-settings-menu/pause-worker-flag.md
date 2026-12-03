---
id: pause-worker-flag
title: Pause flag on simulation worker
status: inprogress
priority: 1
track: noita
depends: []
blocked-by: []
areas: [app-host]
group: pause-settings-menu
---

## Why

Pausing must stop the simulation worker from ticking so the world freezes when the pause overlay is open. No pause state exists anywhere today (GameModel, SimulationWorker, and InputSlot all lack it). Serves the pause-overlay slice.

## Scope

**Changes:**
- `AppleHost/SimulationWorker.swift`: add `isPaused` flag (worker-thread owned), `pause()`/`resume()` public methods, skip `advanceRun()` when paused (do not drain/catch-up scheduler so resume doesn't burst)
- `AppleHost/GameModel.swift`: add `@Published var isPaused`, `pause()`/`resume()` that forward to the worker
- Unit test: `Tests/AppleHostTests/SimulationWorkerPauseTests.swift` — advanceRun skipped while paused, resume continues, no tick burst on resume

**Non-goals:**
- UI overlay, buttons, hit-test (pause-overlay-hud, pause-host-integration)
- Input consumption while paused (pause-host-integration)

## Acceptance

- [ ] `SimulationWorker.pause()` prevents `advanceRun()` from executing on the worker thread
- [ ] Resume after pause continues ticking from the same tick (no burst catch-up)
- [ ] `GameModel.isPaused` published property mirrors worker state
- [ ] `swift test --parallel -c release` passes (AppleHostTests target via xcodebuild)
- [ ] `scripts/checks.sh --quick` PASS