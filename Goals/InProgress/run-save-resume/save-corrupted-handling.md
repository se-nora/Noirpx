---
id: save-corrupted-handling
title: Delete a corrupted save slot from either save picker
status: inprogress
priority: 10
complexity: 5
track: noita
depends: [save-load-game-model, run-load-transition, save-slots-ui-title, save-slots-ui-pause, save-decode-hardening]
blocked-by: []
areas: [app-host, ui, persistence-io]
group: run-save-resume
runner: claude
---

## Why

A damaged save must not be a dead end. The player can see that a slot is corrupted, remove it on purpose and use the slot again.

## Scope

**Starting point.** `save-slots-ui-title` delivers the shared 3-card picker, `SaveStore.slotStatuses()` and the red "Corrupted" badge with blank metadata; corrupted cards cannot be loaded. `save-slots-ui-pause` adds save mode and the overwrite confirmation. `GameModel.deleteSlot` exists but no UI calls it. `SaveStore.delete` ignores every removal error and leaves `.tmp` files. Re-check all of this on `main` before designing.

**In scope (`GameUI` components, AppleHost, `GamePersistence`):**
- A visible "Delete" button on corrupted cards, in load and save mode. Assumption: a button replaces long-press/right-click, because HUD actions fire on touch-down, right mouse casts spells, and VoiceOver only reaches hit regions.
- A confirmation naming the slot, with Delete and Cancel, reusing the dialog from `save-slots-ui-pause`. Nothing behind it is hit-testable, and its Delete button does not sit where the card's Delete button was.
- In save mode, Delete never also starts an overwrite or a save.
- Confirm re-reads the slot status and deletes only a slot that is still corrupted. The picker then refreshes.
- Delete is refused while a load or save is pending.
- `SaveStore.delete` removes the data file first, then the sidecar and both `.tmp` files; it ignores missing files and throws on any other failure, which the picker shows.
- `SaveStore` reports a file larger than the largest legitimate save as corrupted without reading it in full.
- A slot with a valid header and sidecar but damaged content is only found when loading. When decode or restore rejects the content, the slot shows as corrupted (and deletable) until it is deleted, successfully saved to, or the app is relaunched. I/O errors, busy refusals and unsupported format versions do not mark it. Nothing is persisted for this.

**Out of scope:**
- The slot status model, badge and card layout (`save-slots-ui-title`) and overwrite behaviour (`save-slots-ui-pause`)
- Deleting healthy slots; repair or recovery
- Crashes inside decode or restore (`save-decode-hardening`)
- Checking payload digests while listing slots
- The save format, digests and replay goldens

## Acceptance

- [ ] Layout tests, both picker modes: corrupted cards have a Delete hit region, empty and healthy cards do not; while the confirmation is open only its own controls respond
- [ ] `GameModel` tests with a temporary save folder: confirm empties that slot (data, sidecar and `.tmp` files gone) and leaves the others byte-identical; cancel leaves all files byte-identical; a slot that became healthy while the dialog was open is not deleted; delete is refused while a load or save is pending; in save mode nothing is saved
- [ ] `GameModel` tests: a content decode failure turns the slot corrupted; delete or a successful save clears the mark; the excluded failures do not set it. Run with `xcodebuild test -project Noirpx.xcodeproj -scheme Noirpx -destination 'platform=macOS' -only-testing:AppleHostTests` (`scripts/checks.sh` does not run these; if the harness cannot run, record it as unverified and cover the decision logic in a `swift test` target)
- [ ] `SaveStore` tests: `delete` removes all four files, ignores missing ones and throws when the folder is read-only; an oversized file is reported corrupted
- [ ] A failed delete shows an error and the card still reflects what is on disk
- [ ] Deleting the last non-empty slot greys out title Continue once the picker closes
- [ ] New action tags round-trip through `jsonString` and have accessibility labels that include the slot number
- [ ] Manual macOS Debug run with screenshots of the badge with Delete button, the confirmation and the emptied slot; also load a save with a valid header and damaged payload without a crash. The app writes to the real `~/Documents/noirpx/saves`: back that folder up first and restore it afterwards
- [ ] `scripts/checks.sh <worktree> --full` passes (Release tests and macOS Debug build)

## Result

Corrupted save slots (bad header or sidecar mismatch, or a data file over the new size cap `SaveStore.maximumDataFileBytes` = 24 B + 16 MiB, rejected without reading it) now show a red Delete button in both the title load picker and the pause save picker. The button opens a "Delete Slot N?" confirmation whose Delete button never sits where the card's Delete button was. Confirm re-reads the slot from disk and deletes it only if it is still corrupted (`SaveStore.deleteCorrupted`), is refused while a load or Save & Quit is pending, and never saves in save mode. `SaveStore.delete` now removes the data file, the sidecar and both `.tmp` files, ignores missing files, and throws on any other failure; the picker shows that error and re-reads the statuses. There are three new action tags (`slotDeleteRequest:N`, `slotDeleteConfirm`, `slotDeleteCancel`) with accessibility labels. Docs updated: hud.md, save-format.md, INTERFACES.md.

Evidence: opus code review APPROVE plus a focused re-review APPROVE; swift test release runs SaveStore 30/0 and the six picker/a11y suites 103/0; `checks.sh --quick` passed. The three SaveStore defects fail on main (leftover `.tmp` files, no throw on a read-only folder, an over-cap file listed as occupied). QA: ACCEPT WITH LIMITS. PO: ACCEPT. Showcase: none fits, because this is a host save-picker flow and persistence I/O with no simulation, material or rendering behaviour to show.

Scope note: the content-decode mark (Scope's last bullet, Acceptance item 3) moved to `save-corrupted-content-mark`. This goal covers header-detectable corruption only.

Unverified:
- The 9 AppleHost `GameModel` delete tests in `RunLoadTransitionTests` compile but never ran: `xcodebuild test` hung twice with "The test runner hung before establishing connection" (the second attempt used fresh DerivedData with parallel testing off). Not shown at runtime: confirm empties only that slot; cancel and Escape leave files byte-identical in both modes; a slot that became healthy is not deleted; delete is refused while a load or save is pending; save mode writes nothing; a failed delete shows the error and re-reads; deleting the last slot greys out Continue. Their decision logic is covered by `SlotPickerFlowTests` and the `SaveStore` tests.
- Visual check UNVERIFIED with 0 captures. The Release build succeeded, but `~/Documents/noirpx/saves` sat behind a macOS privacy prompt nobody could answer in the unattended session, so the app was not launched. No screenshots of the Delete button, the confirmation, the emptied slot, or the error line in save mode, which is drawn under the dim scrim (a known limitation). Loading a damaged-payload save without a crash was not observed either. All of this is carried by `save-corrupted-handling-gui-verify`.
- `scripts/checks.sh --full` did not complete. In `merge-goal.sh --checks full`, with current main merged, the unit tests passed (xctest 1983 passed, 36 skipped; swift-testing 31 passed) and the macOS Debug build succeeded. The Release `MetalRendererTests` host step then ended "Noirpx (77533) encountered an error (The test runner hung before establishing connection.)" after 351 s with no host test executed, the same hang tracked in Planning `full-gate-test-host-hang`. The goal was delivered on the green quick tier (`--checks quick`), following the 2026-11-24 owner direction.
- Known limitation R7: if the slot changes while the dialog is open, confirm deletes nothing and shows no message; the list just refreshes.
- On tiny non-shipped canvases the Delete button may be smaller than 44 px (documented). No touch or iOS-device observation.
