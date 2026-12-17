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

## Result

Delivered the opt-in replay recorder. `ReplayRecorder` (`Sources/InputAdapters/ReplayRecorder.swift`) writes JSON Lines: a header line (version, seed, size, level, biome, startTick, timestamp, modifiers when present) and then one `{"input":<InputSnapshot>,"tick":N}` line per consumed input. `SimulationWorker` taps the snapshot returned by `inputSlot.consumeTransient()` right after `drainCommands(afterConsuming:)`, so dead and throwing steps still record. HostView creates one recorder per window when the app is launched with `--record-replay`. The format and the rotation rules are in `docs/interfaces/host-and-input.md` ("Replay recording"); the decision is in PLAN.md.

Deliberate differences from the goal text (architect-reviewed):
- Tick lines are nested (`{"input":...,"tick":N}`), start at tick 1 and omit nil fields; the goal showed flat lines from tick 0 with `null`s.
- The tap is the worker's consumed snapshot, not `GameModel.update(at:)`. `N` is the worker-owned consumed-input index, not the simulation tick.
- Recording starts with the `--record-replay` launch argument; there is no debug menu in the app.
- `stopRecording()` throws instead of returning a bare URL; the header adds `modifiers`.
- One file per installed level world (new run, restart, nextLevel, exitSanctuary, loadRun rotate the file), named `<sessionId>-<6-digit sequence>.jsonl`.
- Writes are unbuffered (one `write(2)` per line), so Cmd+Q or a crash loses nothing already recorded. Folder: `NOIRPX_REPLAY_DIR` (absolute only; a bad value disables recording with one stderr line) or `~/Library/Application Support/Noirpx/replays`.
- Only the worker whose own start succeeded records or closes the file (`ownsReplayRecording`), so several windows never share a file.

Showcase scenario: none. This is opt-in tooling with no visible or behavioral change to the game; digests are identical with and without a recorder (hosted tests).

Evidence: code review APPROVE (full diff, then a focused re-review of three minor fixes); 54 XCTest pass for ReplayRecorder/InputSnapshot/BindingStore, 24 hosted ReplayRecorderHostTests plus 64 hosted worker/level/streamed tests with 0 failures; `scripts/checks.sh --quick` rc 0 with the warning gate at 0 new warnings; test inventory ok.

Unverified dimensions:
- The manual criterion was not run in the real app: launching `--muted --record-replay` (and the bad `NOIRPX_REPLAY_DIR` launch) was denied in the unattended session, and the headless host does not wire a recorder. The `HostView` glue (flag, env var, stderr line) therefore has no test or app run; the file format and worker integration are covered by unit and hosted tests. A human can run `mkdir -p /tmp/rr && NOIRPX_REPLAY_DIR=/tmp/rr <Release Noirpx binary> --muted --record-replay`, start a run, play 30 s, quit, and validate `/tmp/rr/*-000001.jsonl` with `python3 -I -c 'import json,sys; [json.loads(l) for l in open(sys.argv[1])]' <file>`.
- Cost is measured on a Mac only (about 91 us median per `record()` call with a full snapshot, one `write(2)` per line); no iPhone figure, and the non-recording path is a single Bool guard, not timed. The "about 330 bytes per tick" figure is an estimate.
- Untested cases: a streamed restart whose control fails keeps the current file; `exitSanctuary` returning nil keeps the current file.
- A death-screen or title-paused run keeps recording (about 70 MB per hour); opt-in, documented.

Follow-ups: the reader and digest verification are the existing goal `replay-player`; a debug-panel toggle for recording is the new goal `replay-recorder-debug-toggle`.