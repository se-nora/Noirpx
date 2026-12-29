---
id: save-load-error-line-lifetime
title: Clear the load error line once its slot is deleted or saved to
status: todo
priority: 31
track: noita
depends: [save-corrupted-content-mark, save-error-player-messages]
blocked-by: []
areas: [app-host, ui]
complexity: 2
runner: claude
refinement-costs: 0.64
refinement-costs-general-purpose: 0.63
refinement-costs-manager: 0.01
---

## Why

PLAN.md pillar 4 (run structure): save failures are reported explicitly, and a
report that outlives its cause misleads. After a damaged save fails to load and
the player deletes that slot, the title screen still shows the load-failure
line above the now empty slot: `GameModel.deleteCorruptedSlot` and
`deleteSlot(slot:)` never touch `RunRequestGate.statusError`, and the gate does
not know which slot its line is about.

## Scope

- `RunRequestGate` (`Sources/GamePresentation/RunPersistenceFlow.swift`)
  records the slot its status line names, when it names one, and gains one
  call that clears the line if it names a given slot. A line about another
  slot, or about no slot, stays.
- `AppleHost/GameModel.swift`: a successful `deleteCorruptedSlot` or
  `deleteSlot(slot:)` makes that call. A failed delete replaces the line with
  the delete error, as it does today.
- Saving already clears the line (`beginSave`, `completeSave`); a test pins
  that for a line naming the saved slot.
- Built on the message mapping of `save-error-player-messages`, which owns the
  text; this goal changes only when the line goes away.

Non-goals: message wording and font glyphs, the corrupted mark, a timeout or a
dismiss button for the line.

## Acceptance

- `GamePresentationTests` on `RunRequestGate`: after a failed load of slot 2,
  clearing for slot 2 empties `statusError`; clearing for slot 1 leaves it; a
  line set without a slot is left by any clear; a later `beginLoad` still
  clears everything.
- `AppleHostTests`: load a slot with a valid header and a damaged payload, see
  the line, confirm Delete on that slot: `saveError` is nil and the slot is
  empty. The same sequence with the delete confirmed on another corrupted slot
  leaves the line.
- `AppleHostTests`: after a failed load of slot 1, a successful save into slot 1
  leaves `saveError` nil.
- `testFailedDeleteShowsErrorAndRereadsStatuses` still passes: a failed delete
  shows the delete error.
- A picture of the title picker after the delete, from a macOS Release
  `--headless` run, shows the empty slot and no error line; its path is in the
  QA evidence. Showcase: a menu state outside a run, so no scenario fits;
  `## Result` says so.
- `swift test` passes; the macOS app builds and launches.

## Result

Written at delivery.
