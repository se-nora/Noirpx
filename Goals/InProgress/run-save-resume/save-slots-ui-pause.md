---
id: save-slots-ui-pause
title: Pause overlay "Save & Quit" + slot picker
status: inprogress
priority: 8
complexity: 5
track: noita
depends: [save-load-game-model, pause-settings-menu, main-menu-title-screen, save-slots-ui-title]
blocked-by: []
areas: [app-host, ui]
group: run-save-resume
runner: claude
---

## Why

Players need to choose where a run is saved and never lose another save by accident. "Save & Quit" on the pause overlay opens the 3-slot picker, asks before overwriting, writes the run, and returns to the title screen.

## Scope

**Starting point.** The pause overlay already lists "Save & Quit" (`.pauseSaveQuit`). `main-menu-title-screen` may have wired it to save straight into slot 1 without asking; this goal replaces that. `save-slots-ui-title` delivers the shared slot picker and slot status model; `run-load-transition` makes saving report success or failure before the run is left. Re-check both on `main`.

**In scope (AppleHost + GamePresentation UI components):**
- "Save & Quit" opens the shared picker in `save` mode.
- Empty slot: saves immediately.
- Occupied or corrupted slot: overwrite confirmation (with the existing run's metadata when readable); confirm saves, cancel writes nothing. A corrupted slot is never treated as empty.
- "Save & Quit" is disabled while `sanctuaryState != .notInSanctuary` and for hardcore runs, which cannot be saved.
- Return to title only after the save succeeded.

**Out of scope:**
- Title-screen Continue list (`save-slots-ui-title`)
- Corrupted-slot delete action (`save-corrupted-handling`)
- Health and wand preview (`save-slot-card-preview`)
- Codec, store and save format changes
- The pause menu's other entries

## Acceptance

- [ ] "Save & Quit" has no hit region in sanctuary and in a hardcore run (layout tests)
- [ ] "Save & Quit" opens the 3-slot picker and writes nothing until a slot is chosen
- [ ] Empty slot saves immediately; occupied and corrupted slots require confirmation; cancel leaves the slot files byte-identical (tests with a temporary save folder)
- [ ] After a successful save the app is on the title screen and the picker shows the new run; after a failed save the run stays and the error is shown
- [ ] UI uses `GameUI` components; each new action has an accessibility label
- [ ] Manual macOS Debug: play, pause, Save & Quit, pick a slot, relaunch, Continue shows it. Back up `~/Documents/noirpx/saves` first and restore it afterwards
- [ ] `scripts/checks.sh <worktree> --full` passes (Release tests and macOS Debug build)

## Result

"Save & Quit" on the pause overlay now opens the shared 3-slot picker in save mode (`SlotPickerMode.save`) instead of saving silently to slot 1. The picker draws over the pause menu with a scrim and a full-screen `.hudPanel` region; all three cards are selectable, and the pause menu registers no hit regions while the picker or dialog is open. An empty slot saves at once. An occupied or corrupted slot first opens a reusable overwrite dialog (`SlotConfirmDialog.swift`, `SlotConfirmation(kind: .overwrite)`, tags `slotOverwriteCancel` / `slotOverwriteConfirm`) showing the existing run's date and summary, or a red "Corrupted" badge; a corrupted slot is never treated as empty. Escape and Close step back dialog → picker → pause menu and are ignored while the save is pending. Slot statuses are re-read on each save-mode selection when no save is in flight. The app goes to the title only after the save succeeds (existing `RunRequestGate` path); a failed Save & Quit closes the picker and dialog, keeps the run paused and shows "Save failed: ..." on the pause menu. "Save & Quit" is greyed with no hit region in a sanctuary and in hardcore runs; the worker's refusal remains the backstop. New accessibility labels, hints and save-mode values. Docs: `docs/interfaces/hud.md`, `INTERFACES.md`. No SimulationCore, GamePersistence, save format, goldens or project-file change.

Checks: focused `swift test -c release --filter 'SlotPicker|PauseSaveSlots|PauseOverlay|PauseIntegration|TitleScreen|StatusErrorLayout|AccessibilityVoiceOver|StandardHUD|SettingsScreen'` 177/0; `scripts/checks.sh --quick` exit 0 (xctest 1909 passed / 36 skipped, swift-testing 31 passed, iOS Simulator Debug build, replay-gate goldens matched); macOS Debug and Release builds succeeded; macOS build-for-testing succeeded (AppleHost tests compile). Delivery gate: `merge-goal.sh --checks quick` (the `--full` gate did not complete, see Unverified). Code review APPROVE (three rounds, all minors addressed), tester PASS (package tests only), QA ACCEPT WITH LIMITS, PO ACCEPT. QA was not skipped.

Unverified:
- AppleHost runtime: the Save & Quit `GameModel` tests in `RunLoadTransitionTests` compile and were read by two reviewers, but `xcodebuild test -only-testing:AppleHostTests/RunLoadTransitionTests -only-testing:AppleHostTests/GameModelTitleScreenTests` ended "The test runner hung before establishing connection" after 351 s with no test executed. File-level byte-identity on cancel, overwrite of only the chosen slot, title-after-save and failure recovery are therefore proven only at the rule level (`SlotPickerFlowTests`) and by reading.
- Release visual check: recorded UNVERIFIED with 0 captures; `screenctl capture` failed 3/3 with SCStreamErrorDomain -3811 although `screenctl doctor` reported screen-recording and accessibility granted. The Release app ran with `CFFIXED_USER_HOME` on a worktree fake home, received no input and exited (PID confirmed).
- `scripts/checks.sh --full` did not complete. At the delivery gate (with current main merged) unit tests passed (xctest 1944 passed / 36 skipped, swift-testing 31 passed) and the macOS Debug build succeeded, but the Release `MetalRendererTests` host step ended "Noirpx (33992) encountered an error (The test runner hung before establishing connection.)" after 351 s with no host test executed — the same hang as `save-slots-ui-title` and `run-load-transition` (Planning `full-gate-test-host-hang`). A first gate attempt instead failed to compile main's new `StreamedRun` host code because `DerivedData/mac-release` held a package build from before main was merged; with that folder moved aside the Release build compiled. Delivered on the green quick tier per the 2026-11-24 owner direction.
- Manual macOS check (play, pause, Save & Quit, pick a slot, relaunch, Continue shows it): not performed.
- iOS narrow canvases fit-tested only; no physical-device touch check. Sanctuary gating tested at package level only.
- The real `~/Documents/noirpx/saves` was never read or written by any agent (the app never saved).
- Showcase: none — this is a pause-menu host UI flow (overlay, picker, dialog) with no simulation behaviour for a `SandboxScenario` to show.
- Follow-up `save-slots-ui-pause-gui-verify` runs the host tests, the Release captures and the relaunch check in a GUI session.
