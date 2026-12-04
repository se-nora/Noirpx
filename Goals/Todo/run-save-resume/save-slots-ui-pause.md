---
id: save-slots-ui-pause
title: Pause overlay "Save & Quit" + slot picker
status: todo
priority: 8
complexity: 6
track: noita
depends: [save-load-game-model, pause-settings-menu]
blocked-by: []
areas: [app-host, ui]
group: run-save-resume
---

## Why

Players need a player-initiated way to persist a run and quit. The pause overlay gains a "Save & Quit" action that opens a 3-slot picker showing each slot's metadata; picking an empty slot saves immediately, picking an occupied slot asks for overwrite confirmation, then writes via `GameModel.saveRun` and returns to the title screen.

## Scope

**In scope (AppleHost + GamePresentation UI components):**
- Pause overlay: add "Save & Quit" button alongside existing pause actions (depends on `pause-settings-menu` for the pause overlay surface).
- Slot picker view (3 cards) rendered with the existing `GameUI` component tree (no SwiftUI in the gameplay path):
  - Each card shows `SaveSlotMetadata`: seed/run name, level + biome, depth, gold, playtime, date, health/wand preview.
  - Empty slot: "Empty" label; tap saves immediately.
  - Occupied slot: tap shows overwrite confirmation dialog ("Overwrite run #X?") with the existing run's metadata; confirm → save, cancel → dismiss.
  - Disable "Save & Quit" while `sanctuaryState != .notInSanctuary` (mirror the codec guard).
- After a successful save: dismiss overlay, transition to title screen.
- Uses `GameModel.saveRun(slot:)` and `GameModel.saveSlots` from `save-load-game-model`.

**Out of scope:**
- Title-screen "Continue" list (separate goal `save-slots-ui-title`)
- Corrupted-slot badge/delete (separate goal `save-corrupted-handling`)
- Codec/store/worker internals (parent goals)
- The pause menu's other settings (owned by `pause-settings-menu`)

## Acceptance

- [ ] Pause overlay shows "Save & Quit"; disabled in sanctuary
- [ ] Tapping "Save & Quit" opens a 3-slot picker with metadata per slot
- [ ] Empty slot saves immediately; occupied slot shows overwrite confirmation before writing
- [ ] After save, the app returns to the title screen and the slot reflects the new run on next open
- [ ] UI uses `GameUI` components; no SwiftUI in the gameplay path
- [ ] Manual macOS Debug: play → pause → Save & Quit → slot → relaunch → slot populated
- [ ] `swift test --parallel -c release` passes; Xcode macOS Debug build succeeds

## Result

Merge summary pending. Pause-side save flow delivered.