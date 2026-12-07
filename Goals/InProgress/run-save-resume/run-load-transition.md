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

Loading a run now leaves the title or pause screen only after the simulation worker confirms success; a failed load stays put, shows the error, and does not show or advance an earlier run. Every save request ends in exactly one success or failure callback (hardcore, sanctuary and no-run saves are refused with readable messages), and pause "Save & Quit" returns to the title only when its own save succeeds, tracked by request id. After a load, play time continues from the saved run's start tick (`SnapshotBundle.runStartTick`). One orange status-error line is drawn on the title and pause screens, truncated with "..." when too long; no button moves. The request gate and save preparation live in GamePresentation (`RunPersistenceFlow.swift`) so package tests reach them, as recorded in PLAN.md.

Checks: `RunLoadTransitionTests` (12) and `GameModelTitleScreenTests` (31) via `xcodebuild test -only-testing:AppleHostTests/...`, 43/0 (macOS Debug); `swift test --filter 'RunPersistenceFlowTests|StatusErrorLayoutTests' -c release` 35/0; title/pause layout regression 40/0; `scripts/checks.sh --quick` green (replay golden unchanged); `--full` runs at merge. Release visual check: damaged-payload Continue stays on the title with the error, and hardcore Save & Quit keeps the pause menu open with the error. Code review APPROVE, QA ACCEPT WITH LIMITS, PO ACCEPT.

No showcase scenario: this is a host save/load screen flow with no simulation behaviour to show; the Release screenshots stand in.

Unverified:
- `scripts/checks.sh --full` did not complete. On two delivery attempts the Release `AppleHostTests/MetalRendererTests` step failed with "test runner hung before establishing connection", and no test executed. All other full-tier steps passed (xctest 1846 passed/36 skipped, swift-testing 31 passed, macOS Debug build succeeded), so the goal was delivered on the green quick tier per the 2026-11-24 owner direction. MetalRendererTests have therefore not run against this change in Release; the change only adds a defaulted field to `SnapshotBundle` and does not touch MetalRenderer. Suspected environmental cause, unconfirmed: a macOS privacy (TCC) prompt for ~/Documents when the test host launches, after the visual check created ~/Documents/noirpx/saves (follow-ups `full-gate-test-host-hang`, `save-store-test-folder`).
- Sanctuary save refusal is tested at package level only (`RunSavePreparation`), not through the worker.
- Play-time continuity after a load is test-only; the game has no on-screen play-time readout (visual check recorded UNVERIFIED for that reason).
- The New Run / Restart play-time test asserts "at most the first frame's `totalSteps`", not exactly 0.
- Behaviour change: inside a sanctuary, play time shows 0 until the tick passes the run's old start tick (saves are refused there anyway).
- Deferred review minors: possibly one stale or black frame between the load-success hop and the worker's `markRunStartApplied`; redundant `@MainActor` on the handlers; `refreshSaveSlots` runs twice after a successful Save & Quit; a 200 ms pump margin in one test.
- The load error shows raw system text ("SimulationCore.SaveError error 19.") and the bitmap font draws the typographic apostrophe as "?" (follow-up `save-error-player-messages`).
- Pre-existing: the title's save summary line sits tight against the bottom of the Continue button.
- No physical iPhone or touch check.
