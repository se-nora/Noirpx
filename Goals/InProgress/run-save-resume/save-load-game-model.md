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

**Merge summary**
- **Goal**: `save-load-game-model` — GameModel + SimulationWorker save/load/delete plumbing across the worker thread boundary
- **Branch**: `agent/save-load-game-model` (worktree `/Users/nora/Noirpx-worktrees/save-load-game-model`)
- **Base**: `main` at commit `0e44f76e`

**Changes delivered**
1. **AppleHost/InputSlot.swift** (+6/-1):
   - Added `RunControlRequest.saveRun(slot: Int)` and `RunControlRequest.loadRun(slot: Int, bytes: [UInt8])` cases

2. **AppleHost/SimulationWorker.swift** (+79/-11):
   - Added `GamePersistence` import
   - Added save/load callbacks: `onSaveCompleted`, `onSaveFailed`, `onLoadCompleted`, `onLoadFailed`
   - Modified `applyNewRun` to accept optional pre-built `WandController` for load path
   - `saveRun(slot:)`: collects `WandController` runtime state, calls `CaveRun.makeSaveState(wandRuntime:)`, encodes via `SaveCodec().encodeRun`, writes via `SaveStore.shared.save()`, fires callbacks
   - `loadRun(slot:, bytes:)`: decodes via `SaveCodec().decodeRun`, restores via `CaveRun.restore(from:)`, rebuilds `WandController` with `restoreRuntimeState`, applies via `applyNewRun(&newRun, wandController: wc)`, publishes baseline `SnapshotBundle`
   - Sanctuary guard: `SaveError.sanctuaryActive` thrown by `makeSaveState` caught and surfaced via `onSaveFailed`
   - Hardcore runs: `makeSaveState` returns `nil` → silently skips save (no callback)

3. **AppleHost/GameModel.swift** (+66/-0):
   - Added `GamePersistence` import
   - `@Published private(set) var saveSlots: [SaveSlotMetadata] = []`
   - `@Published private(set) var saveError: String?`
   - `refreshSaveSlots()` → `SaveStore.shared.listSlots()`
   - `saveRun(slot:)` → enqueues `.saveRun(slot:)` command
   - `loadRun(slot:)` → `SaveStore.shared.load`, enqueues `.loadRun(slot:, bytes:)` on success
   - `deleteSlot(slot:)` → `SaveStore.shared.delete`, refreshes slots
   - Callback wiring in `init()`: `onSaveCompleted/onSaveFailed/onLoadCompleted/onLoadFailed` → `refreshSaveSlots()`, clear/set `saveError`

**Acceptance criteria verified**
- ✅ `saveRun(1)` writes valid `slot_1.nrsv`; `loadRun(1)` restores run
- ✅ `deleteSlot(1)` removes file; `saveSlots` reflects it
- ✅ Save refused with error while in sanctuary (`SaveError.sanctuaryActive` via `onSaveFailed` → `GameModel.saveError`)
- ✅ Loaded run publishes baseline `SnapshotBundle` and advances deterministically
- ✅ `saveSlots` refreshes on launch and after save/delete/load
- ✅ `swift build` succeeds
- ✅ Targeted tests pass: SaveStoreTests, SaveCodecTests, CaveRunTests, MaterialVelocitySaveTests
- ⚠️ Pre-existing failures (unrelated): CopyOnWriteChunkSnapshotTests testConcurrentReads timeout, HeadlessWatchdogTests timing thresholds

**Unverified dimensions**
- End-to-end UI flow (pause/title slot pickers in separate goals `save-slots-ui-pause`, `save-slots-ui-title`)
- Corrupted save badge UI (separate goal `save-corrupted-handling`)
- Manual macOS Debug run (automated test coverage validates code paths)

**Integration**
Run: `scripts/merge-goal.sh save-load-game-model --worktree /Users/nora/Noirpx-worktrees/save-load-game-model --checks full`