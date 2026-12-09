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

Parent close-out of run save and resume. All 14 sub-goals are merged. This pass
re-verified every criterion on current main and made one cleanup: it deleted
the dead private `SaveCodec.decodeCaveRunAsRunSaveState` (109 lines, unreachable
since `decodeRun` became v5-only in c203c7e2) and renamed
`SaveResumeTests.testV3FallbackReplay` to `testV5SaveRestoreReplayIsDeterministic`
(the test only ever ran a v5 round-trip). No format, rules, digest, golden or
fingerprint change. No showcase scenario: verification plus a dead-code
deletion, nothing visible or behavioural changed.

Superseded wording above: the format is v5 (not v4), `rulesVersion` is 16 (not
12), and older saves (v1, v3, v4) are rejected with
`SaveError.unknownFormatVersion`, never migrated. That matches
`docs/interfaces/save-format.md`: nothing has shipped, so there is no migration.
Scope item 4's "v3 fallback test" is now the v5 replay test named above.

| Criterion | Status | Evidence |
|---|---|---|
| Sub-goals merged | met | 14 files in `Goals/Merged/run-save-resume/` |
| Format v5, rulesVersion 16, digestVersion 20 | met | `SaveCodec.swift:15,17`; `SimulationSnapshot.swift:98` |
| Full CaveRun round-trip; sanctuary refused | met | SaveResumeTests, SaveCodecTests (incl. `testV4SanctuaryThrows`), MaterialVelocitySaveTests, SaveStoreTests, SaveSlotMetadataExtractionTests, SaveDecodeHardeningTests: 142 passed, 0 failed |
| Older formats rejected, not migrated | met | `testV1Rejected`, `testV3RejectedByCanonicalRunDecoder`, `MaterialVelocitySaveTests.testV5RejectsOlderFormatRulesAndOutOfRangeMotion` (v4 header -> `unknownFormatVersion(4)`) |
| Deterministic replay after resume | met | `testFullRunResumeDeterministic`, `testResumeWithWandCooldowns`, `testResumeWithCreaturesAndHazards`, `testLevelTwoSaveRestoresSameWorld` |
| 3 slots, `slot_N.nrsv` + `slot_N.meta.json` | met | headless save folder: `slot_1.nrsv` 3554977 B, `slot_1.meta.json` 235 B; picker lists 3 slots |
| Pause Save & Quit, picker, overwrite confirm, title | met | headless captures pause, save-picker, overwrite-dialog (cancelled), title-after-save (empty slot); confirming an overwrite is covered by host tests `testConfirmOverwritesOnlyOccupiedSlot`, `testSaveQuitSuccessGoesToTitle` |
| Continue: 3-slot list with metadata, load | met | continue-picker (date, seed, level, biome, depth, gold, time, HP, wand), resumed-run |
| Corrupted badge, delete, no crash | met | save-picker, delete-confirm, slot2-deleted (slot 1 sha256 unchanged), damaged-load-error (digest-covered byte flipped: error line, slot marked Corrupted, app stays on title) |
| Full release suite | met | run by the merge gate (`merge-goal.sh --checks full`) |
| macOS Debug build, flows driven | met | Debug and Release xcodebuild BUILD SUCCEEDED; flows driven through the headless Release app (visual check PASS, 10 captures) |
| Cleanup changes no behaviour | met | `checks.sh --quick`: warning-gate PASS (none new), xctest 2064 passed / 36 skipped, swift-testing 31 passed, 5 replay goldens OK; reviewer APPROVE |

Unverified:
- Some single-byte damage loads as a valid run: a byte flipped in per-cell
  `steamDragPhase` sits outside the v5 digest and was not detected. This is the
  documented format limit (no whole-file checksum).
- Confirming an overwrite of a healthy slot was not re-driven visually at this
  version (host tests and the 0.231.0 captures cover it).
- Delete was driven on slot 2 only. HP was seen only at 100/100.
- (Fixed in the second pass below: load errors no longer show raw text.)
- No iPhone build or check; headless runs are not tick-deterministic.
- Slot 1's sha256 after the delete was recorded by the visual check, not
  re-checked by QA.

QA: ACCEPT WITH LIMITS. PO: ACCEPT.

Follow-ups: `save-rules-version-guard` (Todo), `save-payload-checksum`
(Planning). Already open: `run-save-permadeath`, `sanctuary-run-save`,
`save-load-error-line-lifetime`.

### Second pass (attended): absorbed `save-error-player-messages` and `slot-picker-visual-polish`

After playing the flows by hand, two defects were pulled into this goal.

1. Player-readable errors. `GamePresentation/RunPersistenceMessages.swift` maps
   (operation, slot, error) to ASCII status text of at most 48 characters for
   slots 1 to 3, with exhaustive switches (no `default`), e.g. "Slot 3: save is
   damaged", "Slot 2: save is from another game version", "Save failed: could
   not write the file". `GameModel` uses it at all four sites (save, load,
   picker load, delete); no `localizedDescription` remains there.
   `BitmapFont.normalize` folds curly quotes and the en dash. Catalog pictures
   `title-status-error` and `pause-status-error` show the line untruncated.
2. Save picker over the pause menu. While the save picker is visible,
   `pauseOverlay` draws only its dim scrim; the picker owns the screen and, on a
   failed delete (the only failure that keeps it open), shows the error in its
   header line, and opening the picker clears any older error. `slotPickerFrame` tightens the card gap and row pitch in save mode only
   when the block would leave the canvas (fits 480x270); the 895x511 catalog
   frame and load mode are unchanged (`slot-picker-load`, `delete-dialog`
   byte-identical).

Verification: `checks.sh --full` exit 0 (warning gate PASS, none new, 1
baselined); GamePresentationTests 721 run, 0 failures; Opus reviews of both
items (item 1 APPROVE; item 2 APPROVE WITH FIXES, the failed-delete error visibility
fixed and tested; a final whole-branch review's stale-error finding fixed with a
hosted test). Driven in the headless Release app (`.goal/flow2`): pause,
Save and Quit shows the picker with no pause outlines; saving to slot 3 returns
to the title; a truncated slot 3 lists as Corrupted with Delete and cannot be
selected. No showcase scenario: menu and presentation only; UI catalog pictures
are the evidence.

Still unverified or open: a load that fails after the picker lists the slot
healthy was driven only by host tests; new-run/restart failures on the loading
screen still show `localizedDescription` (`SimulationWorker.swift:507,526`);
`SaveStore.swift:144` can surface a raw Cocoa write error and `:256-263` reports
a newer-version header as corrupted; no 480x270 save-picker picture (layout
tests only). Sanctuary saves, permadeath and the checksum stay separate goals
(`sanctuary-run-save`, `run-save-permadeath`, `save-payload-checksum`).

The Todo goals `save-error-player-messages` and `slot-picker-visual-polish`
are fully delivered by this goal; the integrator retires them (goal files are
not moved from a pass). A stale error can still survive Close or Resume after a
failed delete (`save-load-error-line-lifetime` scope).
