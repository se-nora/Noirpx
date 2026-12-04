---
id: title-continue-flow
title: Continue button reads save metadata and loads run
status: inprogress
priority: 5
track: noita
depends: [title-screen-hud, save-load-game-model, save-slot-metadata, save-store-io]
blocked-by: []
areas: [app-host, ui]
group: main-menu-title-screen
---

## Why

The Continue button must show save slot metadata (level, biome, depth, gold, playtime) and load the selected run via `run-save-resume`. This depends on the `run-save-resume` goal group delivering `SaveSlotMetadata`, `GameModel.saveSlots`, and `GameModel.loadRun(slot:)`.

## Scope

**Changes:**
- `AppleHost/GameModel.swift`:
  - `@Published var saveSlots: [SaveSlotMetadata] = []` — populated on launch and after save/load
  - `refreshSaveSlots()` — reads from `SaveStore` (from `run-save-resume/save-store-io`)
  - `loadRun(slot: Int)` — enqueues load command via simulation worker; sets `currentScreen = .playing`
- `Sources/GamePresentation/DisplayListState.swift`: Add `saveSlots: [SaveSlotMetadata]` field for title screen
- `Sources/GamePresentation/HUDLayout.swift`:
  - `titleScreen()` reads `state.saveSlots` for Continue button tooltip/metadata preview
  - When Continue tapped, show slot picker if multiple saves (reuse `save-slots-ui-pause` pattern) or load single save directly
- Integration with `run-save-resume` goal group:
  - Depends on `save-slot-metadata` (SaveSlotMetadata struct)
  - Depends on `save-store-io` (SaveStore.readAllSlots)
  - Depends on `save-load-game-model` (GameModel.loadRun)

**Non-goals:**
- Slot picker UI (save-slots-ui-title goal, follows run-save-resume)
- Save/load implementation (run-save-resume parent group)
- Seed entry (title-seed-entry)

## Acceptance

- [ ] `GameModel.saveSlots` populated on init from SaveStore
- [ ] Continue button shows metadata (level, biome, depth, gold, time) when saves exist
- [ ] Continue button disabled (grayed out) when no saves exist
- [ ] Tapping Continue with one save → loads that run, transitions to `.playing`
- [ ] `swift test --parallel -c release` passes
- [ ] Xcode macOS Debug build succeeds