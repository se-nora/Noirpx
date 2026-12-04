---
id: save-store-io
title: GamePersistence target + SaveStore (atomic file I/O for 3 slots)
status: inprogress
priority: 5
track: noita
depends: [save-v4-run-state]
blocked-by: []
areas: [persistence-io]
group: run-save-resume
---

## Why

Save bytes need durable, atomic persistence to the app sandbox. A new `GamePersistence` SwiftPM library (no Foundation/UI/Metal/clock deps beyond `FileManager`, `JSONEncoder`) provides `SaveStore` with atomic write (temp + rename), fixed 3 slots (`slot_1.nrsv..slot_3.nrsv`), and JSON metadata sidecars. This layer is independent of simulation and UI.

## Scope

**In scope (new target `GamePersistence`):**
- `Package.swift`: add `.target(name: "GamePersistence", dependencies: [])` and `.testTarget(name: "GamePersistenceTests", dependencies: ["GamePersistence"])`.
- `Sources/GamePersistence/SaveStore.swift`:
  - `let savesDirectory = FileManager.default.urls(for: .documentDirectory)[0].appendingPathComponent("noirpx/saves", isDirectory: true)`
  - `func save(slot: Int, runBytes: [UInt8], metadata: SaveSlotMetadata) throws` — validates slot 1..3, writes `slot_N.nrsv.tmp` → `rename` to `slot_N.nrsv`, writes `slot_N.meta.json` atomically.
  - `func load(slot: Int) throws -> LoadResult` where `LoadResult = success(Data, SaveSlotMetadata) | corrupted(SaveError) | empty` — reads bytes + sidecar; validates magic `NRSV`, format version, digest; on any failure returns `.corrupted`.
  - `func listSlots() -> [SaveSlotMetadata]` — reads all 3 sidecars; missing/corrupt sidecar → slot omitted or metadata with `formatVersion=0`.
  - `func delete(slot: Int) throws` — removes both `.nrsv` and `.meta.json`.
  - Atomicity: temp file + `FileManager.replaceItemAt` (or `rename` on POSIX); crash mid-write leaves `.tmp` ignored by `listSlots`/`load`.
- `Sources/GamePersistence/SaveSlotMetadata.swift`: `slotIndex: Int`, `seed: UInt64`, `level: Int`, `biomeName: String`, `depthY: Int`, `runGold: Int`, `playTimeTicks: UInt64`, `saveDate: Date`, `formatVersion: UInt16`, `fileSize: Int`. `Codable` for JSON.
- `Tests/GamePersistenceTests/SaveStoreTests.swift`:
  - `testAtomicWriteAndRead`: write slot, kill process (simulated), restart, `listSlots` shows slot, `load` returns identical bytes.
  - `testMetadataSidecar`: all fields match saved run (level, gold, playTimeTicks, date within 1s).
  - `testListEmptyThenSave`: fresh app → all empty; save slot 1 → slot 1 populated.
  - `testCorruptFileIgnored`: garbage `.nrsv` + valid `.meta.json` → `listSlots` skips or metadata shows mismatch.
  - `testDeleteSlot`: delete removes both files; `listSlots` shows empty.

**Out of scope:**
- SimulationCore imports (SaveStore takes `[UInt8]` + `SaveSlotMetadata` only)
- `SaveSlotMetadata` extraction from `CaveRun` (separate goal `save-slot-metadata`)
- UI, GameModel, worker plumbing

## Acceptance

- [ ] `GamePersistence` builds as SwiftPM library; `GamePersistenceTests` target exists
- [ ] `save/load/listSlots/delete` work for 3 fixed slots in `Documents/noirpx/saves/`
- [ ] Atomic write survives simulated crash (temp file ignored)
- [ ] Corrupted file returns `.corrupted` not throw; no crash
- [ ] Sidecar JSON metadata round-trips all fields
- [ ] `swift test --parallel -c release` passes including new tests
- [ ] Xcode project: `GamePersistence` target membership added for new files (manual or xcodegen)

## Result

Merge summary pending. Atomic file persistence layer complete with tests.