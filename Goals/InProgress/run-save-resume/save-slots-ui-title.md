---
id: save-slots-ui-title
title: Title screen "Continue" opens a 3-slot load list
status: inprogress
priority: 7
complexity: 5
track: noita
depends: [main-menu-title-screen, run-load-transition]
blocked-by: []
areas: [app-host, ui, persistence-io]
group: run-save-resume
runner: claude
---

## Why

A permadeath roguelite needs the player to see their saved runs and choose which one to resume. Continue on the title screen opens a list of the 3 save slots, showing what each holds, including damaged slots that must not silently disappear.

## Scope

**Starting point.** `GameModel` has `saveSlots`, `refreshSaveSlots`, `loadRun(slot:)` and `deleteSlot(slot:)`. `title-continue-flow` (0.187.0) shipped no code. `main-menu-title-screen` is expected to deliver the Metal title screen with a Continue button that loads the most recent save directly and shows one metadata line under it. Re-check what it actually merged before designing; this goal replaces both the direct load and that line.

**In scope:**
- Slot status in `GamePersistence`: `SaveStore.slotStatuses()` returns exactly 3 entries in slot order, each empty, occupied (with metadata) or corrupted, using the same header and sidecar rules as `SaveStore.load`. It replaces `listSlots()`, which drops damaged slots and cannot tell the three states apart (remove it and migrate its callers and tests).
- A shared 3-card slot picker in the `GameUI` component tree, with a mode (`load` here; `save` added by `save-slots-ui-pause`) and one parameterised slot-selection tag plus a close tag. This goal owns the card layout and the slot status model.
- Continue always opens the picker, also when only one save exists. Continue is greyed out (not hidden) only when all 3 slots are empty, so a corrupted slot stays reachable.
- Card content: slot number, seed, level, biome, depth, gold, playtime, save date.
- Empty card: "Empty", not selectable.
- Corrupted card: red "Corrupted" badge, slot number, blank metadata, not selectable. Never shown as "Empty".
- Selecting an occupied card loads that slot through the completion-driven load path from `run-load-transition`; a load error is visible and leaves the player on the title screen.
- Slot statuses refresh each time the picker opens.
- While the picker is open, the title buttons behind it are not hit-testable.
- Accessibility labels and `jsonString` round-trips for the new tags.

**Out of scope:**
- Saving and overwriting from pause (`save-slots-ui-pause`)
- Deleting or repairing corrupted slots (`save-corrupted-handling`)
- Health and wand preview on cards (`save-slot-card-preview`)
- `SimulationCore`, the save format, digests and replay goldens
- Checking payload digests while listing (found at load time instead)
- Auto-save, slot renaming, cloud sync, other title menu items, SwiftUI title UI

## Acceptance

- [ ] `slotStatuses()` tests: empty folder gives 3 empty; a valid save gives occupied with the written metadata; bad magic, truncated data, corrupt sidecar and missing sidecar each give corrupted; one corrupted slot leaves the others unchanged
- [ ] Picker layout tests: exactly 3 cards; occupied card shows all eight fields with fixed test values; hit regions only on occupied cards and close; empty card reads "Empty"; corrupted card shows red "Corrupted" and none of its metadata
- [ ] Title layout tests: Continue has no hit region when all slots are empty and has one when any slot is occupied or corrupted; with the picker open, no title button hit regions are registered
- [ ] Each new action tag has an accessibility label and round-trips through `jsonString`
- [ ] `GameModel` tests with a temporary-folder `SaveStore`: Continue opens the picker and stays on `.title` without loading (also with a single save); with two different saves, selecting the older one loads that one, matching saved seed, tick, level, health, gold, mana and creature count; close returns to the plain title; reopening reflects slot files changed in between; loading leaves the slot file byte-identical. Run with `xcodebuild test -project Noirpx.xcodeproj -scheme Noirpx -destination 'platform=macOS' -only-testing:AppleHostTests` (`scripts/checks.sh` does not run these; if the harness cannot run, record it as unverified)
- [ ] `scripts/checks.sh <worktree> --full` passes (Release tests and macOS Debug build)
- [ ] Manual macOS Debug run with a screenshot of the list showing occupied, corrupted and empty cards; selecting the occupied card resumes the run. The app writes to the real `~/Documents/noirpx/saves`: back that folder up first and restore it afterwards

## Result

Continue on the title screen now always opens a 3-card slot picker (`SlotPicker.swift`, mode `.load`, tags `slotPickerSelect:<n>` / `slotPickerClose`). Occupied cards show slot, date, seed, level, biome, depth, gold and playtime and are the only selectable cards; empty cards read "Empty"; corrupted cards show a red "Corrupted" badge and no metadata. Continue is greyed only when all 3 slots are empty. While the picker is open the title registers no hit regions but keeps its error line; a failed load keeps the picker open with the error, a successful load (or return to title, Escape, Close, other title actions) clears it. `SaveStore.slotStatuses()` replaces `listSlots()` and shares one non-trapping header/sidecar validator with `load(slot:)` (reads 24 bytes + sidecar, never the payload); a slot file of 4 GiB + 24 bytes or more no longer traps `load`. Docs: `docs/interfaces/hud.md`, `docs/interfaces/save-format.md`, `INTERFACES.md`.

Checks: focused `swift test --filter 'SaveStoreTests|SlotPicker|TitleScreen|SeedEntryFit|TitleSeedEntry|StatusErrorLayout|AccessibilityVoiceOver|AccessibilitySettings|StandardHUD' -c release` 159/159; `scripts/checks.sh --quick` exit 0 (1873 passed, 36 skipped); macOS Debug/Release and iOS Simulator builds succeeded. Code review APPROVE (two rounds), QA conditional, PO ACCEPT.

Unverified:
- AppleHost runtime (AC5): `GameModelTitleScreenTests` / `RunLoadTransitionTests` picker tests are written and compile, but both `xcodebuild test` attempts ended "The test runner hung before establishing connection" with no test executed. Only the pure decision rules (`SlotPickerFlowTests`) ran.
- Release visual check (AC6): recorded UNVERIFIED with 0 captures; `screenctl capture` failed 5/5 with SCStreamErrorDomain -3811 in the unattended night session. The app launched and exited cleanly with `CFFIXED_USER_HOME` on a worktree fake home, so the real save folder and any Documents privacy prompt were not exercised.
- `scripts/checks.sh --full` did not complete: at the delivery gate the Release AppleHostTests step failed with "The test runner hung before establishing connection" and no host test executed. All other full-tier steps passed (xctest 1873 passed / 36 skipped, swift-testing 31 passed, macOS Debug build succeeded), so the goal was delivered on the green quick tier per the 2026-11-24 owner direction (same hang as run-load-transition; follow-up `full-gate-test-host-hang`).
- iOS narrow layout only fit-tested; no physical-device touch check.
- QA was not skipped. Showcase: none — this is a title-screen host UI flow that a `SandboxScenario` simulation cannot show.
- Follow-up `save-slots-ui-title-gui-verify` runs the host tests and the visual check in a GUI session.
