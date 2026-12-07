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
- [ ] Save folder isolated by launching with `NOIRPX_SAVE_DIR` set to an absolute folder inside the worktree `.goal/`, stated in `## Result`
- [ ] Every launched app PID confirmed exited
- [ ] If the host tests or captures still cannot execute, `## Result` records the exact error and what was tried, and the goal is blocked on a GUI session instead of looping

## Result

Verification only: the corrupted-slot delete flow behaved as specified and no code changed (so no code review or tester round, and no showcase scenario: nothing visible or behavioral is new).

Host tests: `xcodebuild test ... -only-testing:AppleHostTests/RunLoadTransitionTests` (run with `TEST_RUNNER_CFFIXED_USER_HOME` set to a worktree `.goal/testhome`) executed 34 tests with 0 failures. Passed by name: testDeleteConfirmEmptiesCorruptedSlotInLoadPicker, testDeleteCancelAndEscapeLeaveFilesByteIdentical, testSaveModeDeleteCancelAndEscapeLeaveFilesByteIdentical, testSaveModeDeleteWritesNothingAndStaysPaused, testDeleteSkipsSlotThatBecameHealthyWhileDialogOpen, testDeleteRefusedWhileLoadPending, testDeleteRefusedWhileSaveQuitPending, testFailedDeleteShowsErrorAndRereadsStatuses, testDeletingLastNonEmptySlotDisablesContinue.

Release app (screenctl, 16 recorded captures under `build/launch/`, visual check PASS):
- `a-load-picker.png`: slot 1 valid (saved in-app), slot 2 Corrupted with Delete, slot 3 Empty. `b-delete-confirm.png`: "Delete Slot 2?". `c-after-delete.png`: slot 2 Empty, slot 1 unchanged.
- `d-save-picker.png`: Delete on the corrupted card in the pause Save & Quit picker. `e-continue-grey.png`: Continue greyed after deleting the only non-empty (corrupted) slot.
- `f-damaged-load.png`: a save with valid header and sidecar and an all-0xFF payload shows "Failed to load run from slot 3: ... (SimulationCore.SaveError error 19.)"; the app kept running.

Isolation: not by `NOIRPX_SAVE_DIR` as the acceptance asks. The Release binary was built at 16:41, from source that predates that override (commit 3f507881, which also moved the Mac default to Application Support), so the app ran with `CFFIXED_USER_HOME` set to `.goal/fakehome` and saved under `fakehome/Documents/noirpx/saves`. Three sentinel files placed there all listed as Corrupted (`iso-sentinels.png`) before anything was written, which shows the app read only the redirected folder. Processes: the app PID 62708 was stopped by `.goal/stop.sh`; the exit was not logged at the time. In a later pass `ps -p 62708` found no process, and `pgrep` found no Noirpx app or AppleHostTests host still running.

Byte check (`shasum -a 256` of every file in the fake save folder). After Cancel and after Escape the list was identical to the one before the dialog; in save mode, open dialog, Escape and Quit to Menu left it identical too. Before:

```
5d647dd5d9571ed48cc04afb7fccd4e252ff7ec720b8429d581365a3dcd1916e  slot_1.meta.json
dbe1bb48ae2c4ab1bf2c5b3c59987a8bae965cadd3c5f561f108c54917963782  slot_1.nrsv
33b8ec967ad5fc2e41569fc316b38e9a023fabc35ed8cb7dbd2b7cb0379f2d83  slot_2.meta.json
190ec5866025b9e692c90b12b3f4f317d49d96964b06cdbc20c689c305af56f0  slot_2.meta.json.tmp
19b08c8f11df81ad8779ac4fb3c23acd45a364528f1b969afa430b9236d8ff74  slot_2.nrsv
324666711e380df0a9e1effca9bf6782d786ee9b6e2ac874a2d1691641311245  slot_2.nrsv.tmp
```

After confirm (all four slot 2 files gone, slot 1 unchanged):

```
5d647dd5d9571ed48cc04afb7fccd4e252ff7ec720b8429d581365a3dcd1916e  slot_1.meta.json
dbe1bb48ae2c4ab1bf2c5b3c59987a8bae965cadd3c5f561f108c54917963782  slot_1.nrsv
```

Unverified:
- A failed delete's on-screen error and a confirmed delete in save mode: host tests only.
- The confirmation for slots 1 and 3, keyboard focus, VoiceOver, double-click timing, other window sizes, iOS and touch.
- Damaged payloads other than all-0xFF.
- A confirmed GUI delete on a Release build that includes 3f507881 (`NOIRPX_SAVE_DIR` and the Application Support default). The captures here ran on the earlier build. The delete host tests passed on 0.230.0, which includes 3f507881, in `save-slots-ui-pause-gui-verify`. The gap is now an acceptance line in `slot-picker-visual-polish`.

QA: ACCEPT WITH LIMITS (isolation mechanism, unlogged PID exit; both stated above). PO: ACCEPT.
- That the host-test phase never read the real save folder: inferred from the redirect and the tests' temporary save folders; the real folder was deliberately not listed.

Seen, not fixed (outside this goal's scope): the load error shows a raw error code and a "?" for the apostrophe (`save-error-player-messages`); the "Corrupted" badge text sits at the top edge of its red box (since fixed on main by b4d73544); in the save-mode picker, pause-menu outlines show between the cards and the header crowds the Settings border (`slot-picker-visual-polish`).

