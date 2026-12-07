---
id: save-slots-ui-pause-gui-verify
title: Run Save & Quit host tests, Release captures and relaunch check in a GUI session
status: inprogress
priority: 8
complexity: 3
track: noita
depends: [save-slots-ui-pause]
blocked-by: []
areas: [app-host]
group: run-save-resume
runner: claude
---

## Why

`save-slots-ui-pause` shipped with its AppleHost `GameModel` Save & Quit tests never executed (the XCTest host hung before connecting), no screenshots (screen capture failed with SCStreamErrorDomain -3811), and the manual relaunch check not done. Nobody has yet observed at runtime that the save picker writes nothing until a slot is chosen, that cancel leaves slot files byte-identical, that the app reaches the title only after a successful save, and that a failed save returns to the pause menu with the error. A player can lose a save if any of that is wrong.

## Scope

In an attended or daytime session with a working GUI login, run the existing Save & Quit AppleHost tests, capture the Release flow, and do the relaunch check. Fix only defects those runs expose in the Save & Quit picker, overwrite dialog or their tests; no new features. Can share a session with `save-slots-ui-title-gui-verify` (same test command).

Out of scope: new picker or dialog features, corrupted-slot deletion (`save-corrupted-handling`), card previews (`save-slot-card-preview`), fixing the general full-gate host hang (`full-gate-test-host-hang`).

## Acceptance

- [ ] `xcodebuild test -project Noirpx.xcodeproj -scheme Noirpx -destination 'platform=macOS' -only-testing:AppleHostTests/RunLoadTransitionTests -only-testing:AppleHostTests/GameModelTitleScreenTests` executes and reports 0 failures, with the executed test count stated and the Save & Quit tests listed by name as passed (at least testSaveQuitOpensSavePickerWritesNothing, testSaveQuitEmptySlotSavesAndReturnsToTitle, testOccupiedAndCorruptedSlotsAskFirst, testCancelAndEscapeLeaveSlotFilesByteIdentical, testConfirmOverwritesOnlyOccupiedSlot, testConfirmOverwritesCorruptedSlot, testSecondSelectionWhileSaveQuitPendingIgnored, testSaveQuitWriteFailureReturnsToPauseMenuWithError, testNewRunAndReturnToTitleClearSavePicker, testHardcoreSaveQuitIgnoredWorkerStillRefuses, testSlotFilledExternallyAfterPickerOpensAsksBeforeOverwriting, testSaveQuitSuccessGoesToTitle, testResumeBeforeSaveCallbackDoesNotQuit)
- [ ] Release build PNGs with screenctl, save folder holding slot 1 valid (saved in-app), slot 2 garbage bytes, slot 3 absent: (a) pause menu with Save & Quit enabled; (b) save picker showing one occupied, one corrupted, one empty card; (c) overwrite dialog for the occupied slot showing its date and run summary; (d) overwrite dialog for the corrupted slot showing the Corrupted badge; (e) title screen after saving to the empty slot; optional (f) Save & Quit greyed in a hardcore run
- [ ] Cancel check: `shasum` of the slot 1 and slot 2 files (incl. sidecars) taken before opening the dialogs and after Cancel/Escape are identical, both listed in `## Result`
- [ ] Relaunch check: after (e), quit the app and relaunch with the same save folder; Continue's picker shows the newly saved run in the chosen slot (seed matches the run played) and selecting it resumes that run (PNG or written observation)
- [ ] Save folder isolated via a `CFFIXED_USER_HOME` fake home inside the worktree `.goal/`, or `~/Documents/noirpx/saves` backed up before and restored after, stated in `## Result`
- [ ] Every launched app PID confirmed exited
- [ ] If the host tests or captures still cannot execute, `## Result` records the exact error and what was tried, and the goal is blocked on a GUI session instead of looping

## Result

2026-12-07: BLOCKED, not delivered. The captures and relaunch check need a GUI session with the screen unlocked and the display awake.

Host tests (acceptance 1 met), first attempt, no host hang:

`xcodebuild test -project Noirpx.xcodeproj -scheme Noirpx -destination 'platform=macOS' -only-testing:AppleHostTests/RunLoadTransitionTests -only-testing:AppleHostTests/GameModelTitleScreenTests` with `TEST_RUNNER_CFFIXED_USER_HOME=<worktree>/.goal/testhome`: `** TEST SUCCEEDED **`, Executed 65 tests, with 0 failures (GameModelTitleScreenTests 40, RunLoadTransitionTests 25). Log: `.goal/hosttest-1.log`.

Passed by name: testSaveQuitOpensSavePickerWritesNothing, testSaveQuitEmptySlotSavesAndReturnsToTitle, testOccupiedAndCorruptedSlotsAskFirst, testCancelAndEscapeLeaveSlotFilesByteIdentical, testConfirmOverwritesOnlyOccupiedSlot, testConfirmOverwritesCorruptedSlot, testSecondSelectionWhileSaveQuitPendingIgnored, testSaveQuitWriteFailureReturnsToPauseMenuWithError, testNewRunAndReturnToTitleClearSavePicker, testHardcoreSaveQuitIgnoredWorkerStillRefuses, testSlotFilledExternallyAfterPickerOpensAsksBeforeOverwriting, testSaveQuitSuccessGoesToTitle, testResumeBeforeSaveCallbackDoesNotQuit.

GUI run:

- Release build: `** BUILD SUCCEEDED **` (`.goal/build-release.log`).
- App launched once (PID 82040) with `open -n --env CFFIXED_USER_HOME=<worktree>/.goal/fakehome`; redirect confirmed with `ps -E`; PID confirmed exited.
- Capture failed 3 of 3 (plain, by window id 230382, by window id after 60 s): `Error Domain=com.apple.ScreenCaptureKit.SCStreamErrorDomain Code=-3811 "Failed to start stream due to audio/video capture failure"`, although `screenctl doctor` reported screen recording and accessibility granted.
- Cause: a CoreGraphics session check shortly after 13:30 showed `CGSSessionScreenIsLocked=1`, `CGDisplayIsAsleep(main)=1`, display not active. This is likely, not proven, also the cause of the same error in the parent goal.

Not verified: PNGs (a)-(f), the `shasum` cancel check, the relaunch check. No click or key was sent to the app, so nothing was saved.

Save isolation: fake home under `.goal/fakehome`, holding only the prepared garbage `slot_2.nrsv`. The real `~/Documents/noirpx/saves` is unreadable from the unattended session ("Operation not permitted"), so no hash baseline or backup of it exists; the driver wrote nothing to it.

No production or test code changed. No showcase scenario: this verifies a host UI flow with no behaviour change.

Observation for `full-gate-test-host-hang` (one run, not proof): the host connected without hanging when `TEST_RUNNER_CFFIXED_USER_HOME` was set.
