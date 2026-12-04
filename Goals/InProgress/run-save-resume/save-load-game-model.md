---
id: save-load-game-model
title: GameModel + SimulationWorker save/load/delete plumbing
status: inprogress
priority: 7
track: noita
depends: [save-store-io, save-slot-metadata, save-v4-full-roundtrip]
blocked-by: []
areas: [app-host]
group: run-save-resume
---

## Why

The host runs `CaveRun` on a background `SimulationWorker` thread. Save/load must marshal the run across that thread boundary safely: collect the live `CaveRun` + `WandController` runtime state, encode, write via `SaveStore`; on load, read bytes, decode, restore `CaveRun`, rebuild `WandController`s, publish a baseline `SnapshotBundle`. `GameModel` exposes `saveRun/loadRun/deleteSlot` and a published slot list for the UI.

## Scope

**In scope (AppleHost):**
- `AppleHost/InputSlot.swift`: add `RunControlRequest.loadRun(slot: Int, bytes: [UInt8])` and `saveRun(slot: Int)` cases to the worker command channel.
- `AppleHost/SimulationWorker.swift`:
  - Handle `loadRun`: `CaveRun.restore(from: SaveCodec().decodeRun(bytes))`, rebuild `WandController`s with `restoreRuntimeState`, reset double-buffer baseline, publish a fresh `SnapshotBundle`.
  - Handle `saveRun`: on the worker thread, call `CaveRun.makeSaveState(wandRuntime: controllers.map { $0.saveRuntimeState() })`, encode via `SaveCodec().encodeRun`, hand bytes + metadata back to `GameModel` (or write via `SaveStore` on the worker).
  - Guard: refuse to save when `sanctuaryState != .notInSanctuary` (surface error to `GameModel`).
- `AppleHost/GameModel.swift`:
  - `@Published private(set) var saveSlots: [SaveSlotMetadata] = []`, refreshed from `SaveStore.listSlots()`.
  - `func saveRun(slot: Int)` — request worker save, write via `SaveStore`, refresh slots.
  - `func loadRun(slot: Int) throws` — `SaveStore.load`, enqueue `loadRun` command, refresh state.
  - `func deleteSlot(slot: Int)` — `SaveStore.delete`, refresh slots.
  - `func refreshSaveSlots()`.
- Worker command completion/error propagation back to `GameModel` (existing error channel or new callback).

**Out of scope:**
- Slot picker / pause / title UI (separate goals `save-slots-ui-pause`, `save-slots-ui-title`)
- Codec/CaveRun internals (parent goals)
- Corrupted-badge UI (separate goal `save-corrupted-handling`)

## Acceptance

- [ ] `GameModel.saveRun(1)` writes a valid `slot_1.nrsv`; `loadRun(1)` restores the run and resumes `.playing`
- [ ] `deleteSlot(1)` removes the file; `saveSlots` reflects it
- [ ] Save refused (with error) while in sanctuary
- [ ] Loaded run publishes a baseline `SnapshotBundle` and advances deterministically from the loaded tick
- [ ] `saveSlots` refreshes on launch and after save/delete
- [ ] Manual macOS Debug build: save/load round-trip via temporary debug trigger (UI comes later)
- [ ] `swift test --parallel -c release` passes; no regressions

## Result

Merge summary pending. Host save/load/delete plumbing wired across the worker boundary.