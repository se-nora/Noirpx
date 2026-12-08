---
id: save-error-player-messages
title: Load and save errors read as short player-facing messages
status: todo
priority: 30
track: noita
depends: [run-load-transition]
blocked-by: []
areas: [app-host, ui]
complexity: 4
runner: claude
---

## Why

PLAN.md pillar 4 (run structure) and its rule that saves have explicit failure
handling. The status line on the title and pause screens shows
`error.localizedDescription`, so a damaged save reads "Failed to load run from
slot 1: The operation couldn?t be completed. (SimulationCore.SaveError error
19.)": a type name, an error code, and a "?" where `BitmapFont.normalize` has
no mapping for the typographic apostrophe. Only `RunSaveRefusal` has readable
text.

## Scope

- **One mapping, in GamePresentation** (`Sources/GamePresentation/RunPersistenceFlow.swift`
  or a file next to it): a pure function from the operation (load, save,
  delete), the slot and `any Error` to the status-line text. It switches over
  every `SaveError`, `SaveStoreError` and `RunSaveRefusal` case without
  `default`, so a new case does not compile until it has a message. Any other
  error type gets the operation's generic message; `localizedDescription` is
  never shown.
- Messages by cause (wording may be tuned, the grouping may not):
  - damaged content (`RunLoadFailureKind.damagedContent`,
    `SaveStoreError.corruptedSave`, `.jsonDecodeFailed`): "Slot N: save is damaged"
  - version or unknown identifiers (the `SaveError` cases
    `RunLoadFailureKind` classifies as `.notContent`): "Slot N: save is from
    another game version"
  - `SaveStoreError.missingFile`: "Slot N is empty"
  - `SaveStoreError.readFailed` and unknown load errors: "Slot N: could not
    read the save"
  - `SaveStoreError.writeFailed`, `.jsonEncodeFailed` and unknown save errors:
    "Save failed: could not write the file"
  - `RunSaveRefusal`: "Save failed: " plus its existing text
  - delete failures: "Slot N: could not delete the save"
- **Host** (`AppleHost/GameModel.swift`): the four places that build a status
  line from `localizedDescription` (`onSaveFailed`, `onLoadFailed`, the
  `.load` branch of `applySlotPicker`, `deleteCorruptedSlot`) call the mapping.
  The worker callbacks still turn the error into a string on the worker thread.
- **Font** (`Sources/GamePresentation/BitmapFont.swift`): `normalize` maps the
  typographic apostrophes and quotation marks (U+2018, U+2019, U+201C, U+201D)
  and the en dash to their ASCII forms; its doc comment lists them.
- **UI catalog** (`Sources/HUDRender/UICatalog.swift`): entries for the title
  screen and the pause menu with a status error set, since the catalog has no
  picture of that state.

Non-goals: marking or deleting damaged slots, how long the line stays
(`save-load-error-line-lifetime`), the save format, localization.

## Acceptance

- `GamePresentationTests`: for every `SaveError`, `SaveStoreError` and
  `RunSaveRefusal` case and for an unrelated `NSError`, in each operation, the
  message is non-empty, equals `BitmapFont.normalize` of itself, has at most 48
  characters, and contains none of "SaveError", "error ", "(", "?" or
  "operation".
- A test pins the grouping: `.digestMismatch` and `.truncatedInput` give the
  damaged message, `.unknownFormatVersion` and `.unknownMaterial` the version
  message, `.missingFile` the empty message, and each `RunSaveRefusal` keeps its
  text after "Save failed: ".
- `BitmapFont.normalize("couldn\u{2019}t \u{201C}x\u{201D}")` is
  `couldn't "x"`.
- `AppleHostTests`: Continue on a slot with a valid header and a damaged
  payload sets `saveError` to the damaged message for that slot; the existing
  failed-save and failed-delete tests assert the new texts.
- `grep -n "localizedDescription" AppleHost/GameModel.swift` shows no
  save, load or delete status line.
- `HUDRender --catalog <dir>` writes the two new entries; their PNG paths are
  in the QA evidence, and the line is not truncated in either.
- Showcase: the line appears on menu screens outside a run, which scenarios do
  not cover; `## Result` says so and cites the catalog pictures.
- `swift test` passes; the macOS app builds and launches.

## Result

Written at delivery.
