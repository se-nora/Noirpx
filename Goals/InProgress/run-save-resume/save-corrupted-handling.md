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
