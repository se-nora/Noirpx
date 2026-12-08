---
id: save-corrupted-content-mark
title: Mark a slot corrupted when its content fails to decode
status: inprogress
priority: 11
complexity: 3
track: noita
depends: [save-corrupted-handling]
blocked-by: []
areas: [app-host, ui, persistence-io]
group: run-save-resume
runner: claude
---

## Why

A save with a valid header and sidecar but damaged content lists as healthy and only fails when loaded. After that failure the player should see the slot as corrupted and be able to delete it with the Delete button `save-corrupted-handling` added, instead of retrying a load that cannot succeed.

## Scope

**Starting point.** `save-corrupted-handling` delivers the Delete button on `.corrupted` cards in both picker modes, the delete confirmation, `SaveStore.deleteCorrupted(slot:)` (deletes only a slot still corrupted on disk) and `GameModel.deleteCorruptedSlot(slot:)`. `GameModel.handleLoadFailed(request:slot:message:)` shows the load error but does not change the slot's status. Re-check this on `main` before designing.

**In scope (AppleHost `GameModel`, `GamePersistence` only if a typed failure reason is needed):**
- When the worker rejects a slot's content (decode or restore failure), `GameModel` keeps an in-memory mark for that slot and `saveSlotStatuses` shows it as `.corrupted` (Delete button available) until the slot is deleted, successfully saved to, or the app relaunches. Nothing is persisted for this.
- I/O errors, busy refusals and unsupported format versions do not set the mark. The worker's failure must therefore carry a reason the model can tell apart, not only a message string.
- Confirmed delete of a marked slot deletes it even though the header still reads healthy (the mark is the authority for that slot), then clears the mark.

**Out of scope:** checking payload digests while listing slots; repair or recovery; changes to the save format, digests or replay goldens; the picker layout and dialog (`save-corrupted-handling`).

## Acceptance

- [ ] `GameModel` tests with a temporary save folder: a content decode failure turns the slot `.corrupted`; a confirmed delete and a successful save to that slot each clear the mark; an I/O error, a busy refusal and an unsupported format version do not set it
- [ ] Run with `xcodebuild test -project Noirpx.xcodeproj -scheme Noirpx -destination 'platform=macOS' -only-testing:AppleHostTests`; cover the mark decision logic in a `swift test` target as well
- [ ] Manual macOS Release run: load a save with a valid header and damaged payload without a crash; the card then shows Corrupted with Delete, and deleting it empties the slot. Launch with `NOIRPX_SAVE_DIR` set to an absolute folder inside the worktree `.goal/`
- [ ] `scripts/checks.sh <worktree> --quick` passes

## Result

A slot whose content the worker rejects on load lists as Corrupted with Delete until it is deleted, saved to, or the app relaunches. Nothing is persisted. The mark holds the bytes that failed: it also ends when the slot's content changes or cannot be read, and Delete removes a healthy-header slot only while its content still equals those bytes.

Narrower than "decode or restore failure": version and flag refusals, sanctuary, non-`SaveError` failures, and unknown creature, hazard, blueprint or material identifiers mark nothing, because such a save can be intact for a newer build that shares the save folder. Adding a code to any other saved enum needs a `rulesVersion` bump (`docs/interfaces/save-format.md`).

Checks: `CorruptedSlotMarksTests` 9/9, `AppleHostTests` 348/348, `scripts/checks.sh --quick` passed. Headless macOS Release run (save folder `build/launch/run1/saves`, not `.goal/`): the damaged slot showed Corrupted with Delete, and deleting it emptied the slot.

No showcase scenario: the change is host save-slot state, which `CaptureComparison` does not render.

Unverified: physical iPhone, touch and iOS layout; the marked card in the save-mode picker; the mark ending on relaunch (follows from it being memory only); no check enforces the `rulesVersion` rule above.

