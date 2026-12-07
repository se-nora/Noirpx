---
id: save-corrupted-handling-gui-verify
title: Run corrupted-slot delete host tests and Release captures in a GUI session
status: inprogress
priority: 9
complexity: 3
track: noita
depends: [save-corrupted-handling]
blocked-by: []
areas: [app-host]
group: run-save-resume
runner: claude
---

## Why

`save-corrupted-handling` shipped with its 9 AppleHost `GameModel` delete tests never executed (the XCTest host hung before connecting) and no screenshots (the real save folder sat behind a macOS privacy prompt in an unattended session). Nobody has observed at runtime that confirm empties only the corrupted slot, that cancel and save mode leave every file byte-identical, that a failed delete shows an error, or what the Delete button and confirmation look like. A wrong delete loses a player's save.

## Scope

In an attended or daytime session with a working GUI login, run the existing delete tests, capture the Release flow and do the manual delete and damaged-payload checks. Fix only defects those runs expose in the corrupted-slot Delete button, the delete confirmation, `GameModel.deleteCorruptedSlot` or their tests; no new features. Can share a session with `save-slots-ui-title-gui-verify` and `save-slots-ui-pause-gui-verify` (same test host and save-folder setup).

Out of scope: the content-decode mark (`save-corrupted-content-mark`), fixing the general host hang (`full-gate-test-host-hang`), new picker or dialog features.

## Acceptance

- [ ] `xcodebuild test -project Noirpx.xcodeproj -scheme Noirpx -destination 'platform=macOS' -only-testing:AppleHostTests/RunLoadTransitionTests` executes and reports 0 failures, with the executed test count stated and these listed by name as passed: testDeleteConfirmEmptiesCorruptedSlotInLoadPicker, testDeleteCancelAndEscapeLeaveFilesByteIdentical, testSaveModeDeleteCancelAndEscapeLeaveFilesByteIdentical, testSaveModeDeleteWritesNothingAndStaysPaused, testDeleteSkipsSlotThatBecameHealthyWhileDialogOpen, testDeleteRefusedWhileLoadPending, testDeleteRefusedWhileSaveQuitPending, testFailedDeleteShowsErrorAndRereadsStatuses, testDeletingLastNonEmptySlotDisablesContinue
- [ ] Release build PNGs with screenctl, save folder holding slot 1 valid (saved in-app), slot 2 garbage bytes, slot 3 absent: (a) title Continue picker with slot 2 showing the Corrupted badge and Delete button; (b) the delete confirmation "Delete Slot 2?"; (c) the picker after confirm with slot 2 empty and slot 1 unchanged; (d) the save-mode (pause Save & Quit) picker showing the Delete button on a corrupted card; (e) the title after deleting the only non-empty corrupted slot with Continue greyed
- [ ] Byte check: `shasum` of every slot file (incl. sidecars) before opening the delete dialog and after Cancel/Escape are identical; after confirm, only slot 2's data, sidecar and `.tmp` files are gone and slot 1's hashes are unchanged; both lists in `## Result`
- [ ] Load a save with a valid header and sidecar but a damaged payload: no crash, an error is shown (PNG or written observation)
- [ ] Save folder isolated via a `CFFIXED_USER_HOME` fake home inside the worktree `.goal/` (preferred), or `~/Documents/noirpx/saves` backed up before and restored after; stated in `## Result`
- [ ] Every launched app PID confirmed exited
- [ ] If the host tests or captures still cannot execute, `## Result` records the exact error and what was tried, and the goal is blocked on a GUI session instead of looping

## Result

