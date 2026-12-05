---
id: save-corrupted-handling
title: Corrupted save handling — red badge, delete, no crash
status: planning
priority: 10
complexity: 4
track: noita
depends: [save-load-game-model, save-slots-ui-title, save-slots-ui-pause]
blocked-by: []
areas: [app-host, ui]
group: run-save-resume
---

## Why

`SaveStore.load` returns `.corrupted(SaveError)` for bad magic, truncation, digest mismatch, or metadata sidecar parse failure. The UI must surface this gracefully: a red "Corrupted" badge on the slot card, blank metadata, and a long-press/right-click delete action. The app must never crash on corrupted data.

## Scope

**In scope:**
- `SaveStore.load(slot:)` already returns `.corrupted` on any decode failure (per `save-store-io`). The Continue list (from `save-slots-ui-title`) consumes this:
  - Corrupted slot: metadata fields blank, card shows a red "Corrupted" label/badge.
  - Long-press (iOS) / right-click (macOS) on corrupted slot → "Delete" confirmation → `SaveStore.delete(slot:)` → slot becomes empty.
  - Never show a load action for corrupted slots; tapping does nothing or shows an alert "This save is corrupted and cannot be loaded. Delete it?"
- Pause slot picker (from `save-slots-ui-pause`): same corrupted badge + delete action for completeness.
- No crash, no unhandled exception, no silent data loss (the `.corrupted` result is explicit).

**Out of scope:**
- `SaveStore` internals (parent goal)
- Auto-repair or migration (v3 fallback is codec-level; file-level corruption is fatal for that slot)
- UI for non-corrupted slots (parent goals)

## Acceptance

- [ ] Writing garbage to `slot_1.nrsv` + valid sidecar → Continue shows red "Corrupted" badge, blank metadata
- [ ] Long-press/right-click on corrupted slot → delete confirmation → slot becomes empty
- [ ] App does not crash on launch, entering Continue, or tapping corrupted slot
- [ ] Valid slots still load normally; corruption in one slot doesn't affect others
- [ ] Manual macOS Debug: corrupt a slot file, verify badge + delete works
- [ ] `swift test --parallel -c release` passes

## Re-validate

Moved back to Planning because the goal file is out of date with the code.
The refinement pass must re-validate it against current `main` before it
returns to Todo: check whether the work is already delivered, rewrite Scope
and Acceptance to what is actually left, and set `complexity` again. If
nothing is left, drop it (`Goals/Dropped/<yyyy-MM-dd>.<id>.md` with a
`## Drop reason`) and remove it from its parent's `depends` in the same merge.

Found during the 2026-12-04 queue review:
- The file carries a `## Result` ("Merge summary pending. Corrupted-save UX delivered safely.") although it was never merged; verify what exists and clear that premature Result.

Found while refining `save-slots-ui-title` (2026-12-05):
- The slot status model and the red "Corrupted" badge belong to `save-slots-ui-title`, and `save-slots-ui-pause` reuses them. What is left here is the delete action, its confirmation and the alert, on both pickers.
- `SaveStore.load` does not check the payload digest; such damage is only found when the worker decodes. `run-load-transition` keeps the player on the title screen with an error then.

## Result