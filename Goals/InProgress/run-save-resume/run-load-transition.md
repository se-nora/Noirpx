---
id: run-load-transition
title: Leave a screen only after a run load or save has succeeded
status: inprogress
priority: 6
complexity: 5
track: noita
depends: [main-menu-title-screen, save-load-game-model]
blocked-by: []
areas: [app-host, ui]
group: run-save-resume
runner: claude
---

## Why

Resuming a run must be trustworthy before it gets a slot list. `GameModel.loadRun` switches to `.playing` before the simulation worker has decoded the save, so a damaged payload leaves a stuck loading overlay or silently resumes the previous run, and the error is never displayed.

## Scope

**Starting point.** `GameModel.loadRun` calls `setAppScreen(.playing)` and then enqueues the command; `SimulationWorker` decodes and restores afterwards, and `onLoadFailed` only sets `saveError`, which no view shows. `loadRun` also skips resets that `newRun()` performs. The worker's hardcore save path (`makeSaveState` returns `nil`) ends without any callback. `main-menu-title-screen` may have changed these paths (one-tap Continue, pause "Save & Quit"); re-check what it merged.

**In scope (AppleHost, plus HUD text for errors):**
- Load is completion-driven: stay on the current screen until the worker reports success, then reset and enter `.playing`; on failure stay, and show the error.
- A second load or a New Run cannot be queued while a load is pending.
- `newRun`, `restart` and load share one begin-run reset (input, brush, loading overlay, pause flag). Returning to title does not leave the run flagged as paused.
- HUD and death-summary play time after a load continues from the saved run's start, not from the moment of loading.
- Every save attempt reports success or failure, including the hardcore case.
- If pause "Save & Quit" on `main` saves and leaves the run, it leaves only after success; on failure (sanctuary, hardcore, write error) the run stays and the error is shown.
- Optional cleanup if it simplifies testing: inject `SaveStore` into `GameModel` and the worker in place of any global test override.

**Out of scope:**
- Slot list UI (`save-slots-ui-title`), slot picker and overwrite confirmation (`save-slots-ui-pause`), delete (`save-corrupted-handling`)
- `SimulationCore`, the save format, digests and replay goldens

## Acceptance

- [ ] Loading a save with a valid header and sidecar but damaged payload, from the title with no earlier run, stays on `.title`, shows an error and no loading overlay
- [ ] The same failure with an earlier run in memory does not advance or display that run
- [ ] A successful load from the title enters `.playing` at the saved seed and tick, unpaused, with no loading overlay, including after pause then return to title
- [ ] After loading, HUD play time equals saved tick minus saved run start (within the ticks advanced since)
- [ ] A refused save (sanctuary, hardcore) produces a visible error and does not leave the run or change any slot file
- [ ] These are covered by `GameModel` tests using a temporary save folder (`xcodebuild test -project Noirpx.xcodeproj -scheme Noirpx -destination 'platform=macOS' -only-testing:AppleHostTests`; `scripts/checks.sh` does not run them, so if the harness cannot run, record it as unverified and cover the decision logic in a `swift test` target)
- [ ] `scripts/checks.sh <worktree> --full` passes (Release tests and macOS Debug build)

## Result
