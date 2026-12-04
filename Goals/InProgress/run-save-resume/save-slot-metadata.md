---
id: save-slot-metadata
title: SaveSlotMetadata extraction from CaveRun / SnapshotBundle
status: inprogress
priority: 6
track: noita
depends: [save-store-io, save-v4-full-roundtrip]
blocked-by: []
areas: [persistence-io]
group: run-save-resume
---

## Why

The save-slot UI needs per-slot previews (seed, level/biome, depth, gold, playtime, date, health/wand). `SaveSlotMetadata` is defined by `save-store-io`, but the extraction logic from a live `CaveRun` / `SnapshotBundle` lives here. Keeping extraction separate lets `SaveStore` stay simulation-agnostic while giving the host a single call to build metadata at save time.

## Scope

**In scope:**
- `SaveSlotMetadata.init(run: CaveRun, slot: Int, date: Date, fileSize: Int)` (or a `GamePersistence` extension if `CaveRun` import is acceptable) — extract:
  - `seed` = `run.seed`
  - `level` = `run.level`
  - `biomeName` = `run.biomeName`
  - `depthY` = descent depth from `run.character.position.y` (or `sessionBestDepth` if added)
  - `runGold` = `run.runGold`
  - `playTimeTicks` = `run.currentTick - run.runStartTick`
  - `formatVersion` = `SaveCodec.v2FormatVersion`
  - `fileSize` = encoded byte count
  - `saveDate` = passed date
- Character preview fields if the struct carries them: `health`/`maxHealth`, active wand slot spell name. If the PO metadata list requires them, extend `SaveSlotMetadata` (coordinate with `save-store-io`; may be added in that goal's struct from the start).
- Unit test: `SaveSlotMetadataTests.testExtraction` — construct a `CaveRun` with known seed/level/gold/tick, extract metadata, assert every field.
- `playTimeTicks` semantics: ticks while `outcome == .playing`; `currentTick - runStartTick`.

**Out of scope:**
- `SaveStore` file I/O (parent goal `save-store-io`)
- UI rendering (parent goals `save-slots-ui-pause`, `save-slots-ui-title`)
- `currentLevel`/`sessionBestDepth` new CaveRun fields — if not already present, add them in `save-v4-full-roundtrip` or here as needed; document the addition.

## Acceptance

- [ ] Metadata extraction function maps every field from a live `CaveRun` correctly
- [ ] `testExtraction` passes: known seed/level/gold/tick → exact metadata
- [ ] `playTimeTicks` = `currentTick - runStartTick`
- [ ] If health/wand preview fields added, they are populated and tested
- [ ] `swift test --parallel -c release` passes

## Result

Implemented `SaveSlotMetadata.from(run:slot:date:fileSize:)` convenience factory plus `SaveSlotMetadataExtraction` struct in `Sources/SimulationCore/Persistence/SaveSlotMetadataExtraction.swift`.

Architecture decisions:
- Extraction lives in `SimulationCore/Persistence/` (has access to `CaveRun` internals); `GamePersistence` stays simulation-agnostic with no `SimulationCore` import.
- `SimulationCore` depends on `GamePersistence` in `Package.swift` (one new dependency edge).
- `depthY` = `run.character.position.y - run.world.spawn.y` (descent depth from spawn).
- `playTimeTicks` = `run.currentTick - run.runStartTick` (ticks while outcome == .playing).
- `formatVersion` = `SaveCodec.v4FormatVersion` (4).
- `SaveSlotMetadata.from(...)` delegates to `SaveSlotMetadataExtraction().metadata(from:...)`.

Field mapping verified by unit tests:
- `slotIndex`, `seed`, `level`, `biomeName`, `depthY`, `runGold`, `playTimeTicks`, `saveDate`, `formatVersion`, `fileSize` — all map 1:1 from live `CaveRun`.

Files changed:
- `Sources/SimulationCore/Persistence/SaveSlotMetadataExtraction.swift` (new) — extraction struct + convenience factory.
- `Tests/SimulationCoreTests/SaveSlotMetadataExtractionTests.swift` (new) — `testExtraction` + `testExtractionMultipleSeeds`, asserting every field.
- `Package.swift` (modified) — added `GamePersistence` dependency to `SimulationCoreTests` target.

Verification:
- `swift test --parallel -c release` — full suite green, 0 failures.
- `SaveSlotMetadataExtractionTests/testExtraction` — passed.
- `SaveSlotMetadataExtractionTests/testExtractionMultipleSeeds` — passed.