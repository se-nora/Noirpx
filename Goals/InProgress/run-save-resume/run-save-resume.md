---
id: run-save-resume
title: Full run save and resume (session meta + save slots UI)
status: inprogress
priority: 1
complexity: 3
track: noita
depends: [save-v4-run-state, save-v4-backward-compat, save-v4-full-roundtrip, save-v4-tests, save-store-io, save-slot-metadata, save-load-game-model, run-load-transition, save-slots-ui-title, save-slots-ui-pause, save-decode-hardening, save-corrupted-handling, save-corrupted-content-mark, save-slot-card-preview]
blocked-by: []
areas: [persistence-core, persistence-io, app-host, ui]
group: run-save-resume
runner: claude
---

## Why

Current `SaveCodec.v2` (format version 3) only saves the simulation grid state and character kinematics. It explicitly does NOT persist: creatures, wands, flask, health, gold, perks, level, outcome, sanctuary state, world metadata, biome hazards. This means runs cannot be truly saved and resumed — quitting loses everything. A roguelite with permadeath needs the ability to pause a run and resume later, and multiple save slots for experimentation. This parent goal delivers the full feature: v4 codec with full session state, 3 save slots persisted to app sandbox, and player-facing UI (Pause → "Save & Quit", Title → "Continue").

## Scope

This is a parent goal tracking the sub-goals listed in `depends`. They deliver in this logical order:

1. **Core codec v4** (`save-v4-run-state`): Bump `v2FormatVersion = 4`; extend `SaveCodec.encodeRun/decodeRun` to serialize all CaveRun fields (simulation, character, creatures, wands loadout + runtime, flask, progression, perks, world meta, biome hazards). New `RunSaveState` struct. Canonical traversal orders for determinism.

2. **Backward compatibility** (`save-v4-backward-compat`): `decodeRun` accepts format version 3; supplies documented defaults for all new fields (level=1, empty creatures/perks/flask, default wands, etc.) while restoring the v3 simulation grid exactly.

3. **CaveRun integration** (`save-v4-full-roundtrip`): Add `CaveRun.makeSaveState(wandRuntime:)` → `RunSaveState` and `CaveRun.restore(from:)` → reconstructs full runnable `CaveRun` (regenerates world from chunks, restores all fields). `encodedCaveRun()` deprecated; throws `SaveError.sanctuaryActive` if sanctuary active.

4. **Deterministic replay tests** (`save-v4-tests`): Full `SaveResumeTests` equivalence for 200 ticks with creatures, wand casts, health/gold/perk changes, flask use, level transitions. v3 fallback test. Sanctuary guard test.

5. **File persistence layer** (`save-store-io`): New `GamePersistence` SwiftPM target. `SaveStore` with atomic write (temp + rename) to `slot_1.nrsv..slot_3.nrsv` in the save folder (README, "Save folder") + JSON sidecar `slot_N.meta.json` for metadata. `listSlots() -> [SaveSlotMetadata]`, `save/load/delete`. No simulation imports.

6. **Slot metadata** (`save-slot-metadata`): `SaveSlotMetadata` struct (slotIndex, seed, level, biomeName, depthY, runGold, playTimeTicks, saveDate, formatVersion, fileSize). Extraction from `CaveRun` / `SnapshotBundle` for UI previews.

7. **GameModel bridge** (`save-load-game-model`): `GameModel.saveRun(slot:)`, `loadRun(slot:)`, `deleteSlot(slot:)`; `@Published var saveSlots: [SaveSlotMetadata]` refreshed from `SaveStore`. Worker command plumbing: `RunControlRequest.loadRun/saveRun`.

8. **Load/save transitions** (`run-load-transition`): A screen is left only after the worker reports that the load or save succeeded; failures are visible.

9. **Title UI** (`save-slots-ui-title`): Main menu "Continue" → 3-slot picker with metadata, built on a shared slot picker and an empty/occupied/corrupted slot status. Corrupted slots show a red "Corrupted" badge and blank metadata.

10. **Pause UI** (`save-slots-ui-pause`): Pause overlay "Save & Quit" button → the shared picker in save mode. Occupied slots show overwrite confirmation; empty slots save immediately; return to title after a successful save.

11. **Corrupted handling** (`save-decode-hardening`, `save-corrupted-handling`): Damaged run data is rejected with an error instead of crashing; corrupted slots get a Delete button with confirmation.

12. **Card preview** (`save-slot-card-preview`): Health and wand preview in the slot metadata and on the cards.

## Acceptance

- [ ] All sub-goals listed in `depends` merged
- [ ] `v2FormatVersion == 4` with `rulesVersion = 12` (session state in digest/order)
- [ ] Full CaveRun round-trip: creatures, wands (loadout + runtime), flask, health, gold, perks, level, outcome, sanctuary, world meta, biome hazards
- [ ] v3 saves decode with defaults; v1 Beacon Run rejected
- [ ] Deterministic replay: save at tick M, load, advance N ticks → matches unsaved control
- [ ] 3 save slots persisted to `slot_1..3.nrsv` in the save folder + sidecar metadata
- [ ] Pause "Save & Quit" → slot picker → overwrite confirm → title screen
- [ ] Title "Continue" → 3-slot list with metadata (seed, level/biome, depth, gold, time, date, health/wand preview)
- [ ] Corrupted slot shows red badge, allows delete, no crash
- [ ] `swift test --parallel -c release` passes including new tests
- [ ] Xcode macOS Debug build succeeds, manual save/load flows work

## Result