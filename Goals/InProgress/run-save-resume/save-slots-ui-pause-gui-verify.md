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
- [ ] Save folder isolated by launching with `NOIRPX_SAVE_DIR` set to an absolute folder inside the worktree `.goal/`, stated in `## Result`
- [ ] Every launched app PID confirmed exited
- [ ] If the host tests or captures still cannot execute, `## Result` records the exact error and what was tried, and the goal is blocked on a GUI session instead of looping

## Result

2026-12-07: all acceptance checks run in an attended GUI session; one defect found and fixed. Claimed with `--force` over the `app-host` area overlap, on the project owner's instruction.

**Host tests.** The command in Acceptance with `TEST_RUNNER_CFFIXED_USER_HOME=<worktree>/.goal/testhome`, after merging main 0.230.0: `** TEST SUCCEEDED **`, 74 executed, 0 failures (GameModelTitleScreenTests 40, RunLoadTransitionTests 34). Log: `.goal/hosttest-3.log`. Passed by name: testSaveQuitOpensSavePickerWritesNothing, testSaveQuitEmptySlotSavesAndReturnsToTitle, testOccupiedAndCorruptedSlotsAskFirst, testCancelAndEscapeLeaveSlotFilesByteIdentical, testConfirmOverwritesOnlyOccupiedSlot, testConfirmOverwritesCorruptedSlot, testSecondSelectionWhileSaveQuitPendingIgnored, testSaveQuitWriteFailureReturnsToPauseMenuWithError, testNewRunAndReturnToTitleClearSavePicker, testHardcoreSaveQuitIgnoredWorkerStillRefuses, testSlotFilledExternallyAfterPickerOpensAsksBeforeOverwriting, testSaveQuitSuccessGoesToTitle, testResumeBeforeSaveCallbackDoesNotQuit.

**Defect fixed.** The red "Corrupted" badge sat below its own text in the picker card and the overwrite dialog. Both now use `SlotPickerStyle.corruptedBadgeItems`; test `testCorruptedBadgeIsCenteredOnItsGlyphs`. `swift test --filter GamePresentationTests`: 663 tests, 1 skipped, 0 failures.

**Release captures** (merged 0.230.0 with the fix, in `build/launch/`): (a) `71-a-pause.png`, (b) `72-b-picker.png`, (c) `73-c.png`, (d) `76-d.png`, (e) `79-e-title.png`, (f) `82-f-hardcore-pause.png`.

**Cancel check.** Cancel and Escape on both overwrite dialogs returned to the picker and wrote nothing; slot 3 stayed absent. `shasum -a 256` before opening the dialogs and after were identical:

| File | Before | After |
|---|---|---|
| `slot_1.nrsv` | `d8632fe6c69ced8d667aa257b9735c072c95540bb181c9e339c1f62513822c02` | `d8632fe6c69ced8d667aa257b9735c072c95540bb181c9e339c1f62513822c02` |
| `slot_1.meta.json` | `b32ff41ea4303ce6c2004ea9f25132c885eaee2c1b130a30ee5e4d195423bce3` | `b32ff41ea4303ce6c2004ea9f25132c885eaee2c1b130a30ee5e4d195423bce3` |
| `slot_2.nrsv` | `8f5eb9509dcfc5b6da53e2bf17fd24a1d57a16a778690cab3a16e8c165954005` | `8f5eb9509dcfc5b6da53e2bf17fd24a1d57a16a778690cab3a16e8c165954005` |

Slot 2 is garbage bytes with no sidecar.

**Relaunch check.** After (e) the app was quit and relaunched on the same folder: Continue showed the new run in slot 3 with seed 2108033763821709906 (`80-relaunch-continue.png`), and selecting it resumed that seed at the saved position, Pos (-495, 234) (`70-presave-debug.png`, `81-resumed-debug.png`).

**Isolation.** Final launches set `NOIRPX_SAVE_DIR=<worktree>/.goal/saves` (and `CFFIXED_USER_HOME=<worktree>/.goal/fakehome`), confirmed with `ps -E`. Slot 1 there was saved in-app before main moved the save folder and was copied in. Every launched app PID was confirmed exited.

**Observation, not reproduced.** In one sequence of dialog clicks and Escapes on the pre-merge fixed build, the world map showed behind the pause menu; `m` closed it. Replaying the preceding steps did not show it again. Cause unknown.

No showcase scenario: the change is menu badge layout, which simulation scenarios and `CaptureComparison` do not render.
