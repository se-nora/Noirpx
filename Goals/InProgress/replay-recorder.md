---
id: replay-recorder
title: JSON Lines replay recorder with header + snapshot per tick
status: inprogress
priority: 41
complexity: 5
track: feature
depends: [input-snapshot-contract]
blocked-by: []
areas: [replay]
runner: claude
group: input-controls-core
---

## Why

Deterministic replay requires recording the exact `InputSnapshot` sequence for a run. This slice implements the recorder that writes JSON Lines format: a header line followed by one `InputSnapshot` per tick.

## Scope

Create `Sources/InputAdapters/ReplayRecorder.swift`:

1. **Header format** (first line):
   ```json
   {"version": 1, "seed": 42, "size": {"width": 1024, "height": 512}, "level": 1, "biome": "surface", "startTick": 0, "timestamp": "2026-11-26T12:00:00Z"}
   ```

2. **Per-tick lines** (one per simulation tick):
   - All `InputSnapshot` fields JSON-encoded using `Codable`
   - `CellPosition` → `{"x": Int, "y": Int}`
   - `Material` → rawValue (Int)
   - Enums → string tag + associated values
   - Example (matching architect's contract):
   ```json
   {"tick": 0, "horizontal": 0, "jump": false, "heldJump": false, "paintHeld": false, "paintCell": null, "castHeld": false, "castAim": null, "brushRadius": 1, "selectedMaterial": 1, "paintClicks": [], "fluidActions": [], "wandSlotDelta": 0, "craftingActions": [], "runControl": null}
   ```

3. **Recorder API**:
   ```swift
   public final class ReplayRecorder {
       public private(set) var isRecording = false
       public func startRecording(runInfo: RunInfo) throws
       public func record(snapshot: InputSnapshot, tick: UInt64)
       public func stopRecording() -> URL  // returns file URL
   }
   ```

4. **File location**: `~/Library/Application Support/Noirpx/replays/<run-id>.jsonl`
   - `<run-id>` = UUID or timestamp-based unique identifier

5. **Integration**:
   - `GameModel` holds optional `ReplayRecorder`
   - When recording enabled, `update(at:)` calls `recorder.record(snapshot, tick: worker.currentTick)`
   - Header written on `startRecording()` with run metadata

## Acceptance

- `ReplayRecorder` compiles and writes valid JSON Lines
- Header contains all required fields (version, seed, size, level, biome, startTick, timestamp)
- Each tick produces one valid JSON line with all `InputSnapshot` fields (using architect's field names)
- File written to correct Application Support directory
- Unit test: `testReplayRecorder_roundtrip` — record 100 ticks → file is valid JSON Lines
- Unit test: `testReplayRecorder_header` — header contains correct run metadata
- Manual: Start recording (debug menu), play 30 sec, stop → file exists and is valid JSON
- No performance impact when not recording (branch prediction)