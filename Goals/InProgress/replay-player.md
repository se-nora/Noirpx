---
id: replay-player
title: JSON Lines replay player → InputSnapshot sequence
status: inprogress
priority: 41
complexity: 5
track: feature
depends: [replay-recorder, gamemodel-adapter]
blocked-by: []
areas: [replay]
runner: claude
group: input-controls-core
---

## Why

Playback reads the recorded JSON Lines file and produces `InputSnapshot` sequence for deterministic replay. `GameModel` in playback mode calls `player.nextSnapshot()` instead of `adapter.tick(previous:)`.

## Scope

Create `Sources/InputAdapters/ReplayPlayer.swift`:

1. **Player API**:
   ```swift
   public final class ReplayPlayer {
       public private(set) var isPlaying = false
       public var header: ReplayHeader { get }
       public func startPlayback(url: URL) throws
       public func nextSnapshot() -> InputSnapshot?  // nil at EOF
       public func stopPlayback()
   }
   ```

2. **ReplayHeader struct** (decoded from first line):
   - `version: Int`
   - `seed: UInt64`
   - `size: (width: Int, height: Int)`
   - `level: Int`
   - `biome: String`
   - `startTick: UInt64`
   - `timestamp: Date`

3. **Playback logic**:
   - Open file, read header line, validate version
   - `nextSnapshot()` reads next line, decodes to `InputSnapshot` (using `Codable`)
   - Returns `nil` at EOF (end of recording)
   - Handles missing/extra fields gracefully (defaults for forward/backward compat)

4. **Integration**:
   - `GameModel` holds optional `ReplayPlayer`
   - When playing back, `update(at:)` calls `player.nextSnapshot()` instead of `adapter.tick(previous:)`
   - If `nil`, stop playback and fall back to live adapter
   - Run header `seed` must match new run seed for bit-identical replay

5. **Error handling**:
   - Malformed JSON → throw `ReplayError.corrupted`
   - Version mismatch → throw `ReplayError.unsupportedVersion`
   - Missing file → throw `ReplayError.notFound`

## Acceptance

- `ReplayPlayer` compiles and reads JSON Lines correctly
- `startPlayback(url:)` parses header, validates version
- `nextSnapshot()` returns `InputSnapshot` per tick, `nil` at EOF
- Unit test: `testReplayPlayer_roundtrip` — playback produces identical `InputSnapshot` sequence as recorded
- Unit test: `testReplayPlayer_errors` — malformed JSON, version mismatch, missing file throw correct errors
- Integration test: `CaveRunTests.testDeterministicReplay` — record run, playback → bit-identical `SimulationSnapshot.digest` at each tick
- Manual: Record replay, play back → character follows exact same path
- Replay with same seed produces identical outcome (playing/died, health, position)

## Result

First slice: `ReplayPlayer` and `ReplayHeader`/`ReplayError` in `Sources/InputAdapters/ReplayPlayer.swift`, lenient `InputSnapshot` decoding, `Tests/InputAdaptersTests/ReplayPlayerTests.swift`, docs (`docs/interfaces/host-and-input.md#replay-playback`) and PLAN.md. A fast test drives a 256x128 cave run from its own recording and matches digest, position, health and outcome on every tick; an empty-input run diverges.

Deviations from the API sketch: `nextSnapshot()` throws (a corrupted or out-of-order line ends playback); `header` is optional (nil when not playing); `startPlayback` returns the header; `ReplayHeader` exposes `width`/`height` instead of a `size` tuple and adds `modifiers` and `runInfo`; errors carry path and line, and `cannotRead`, `alreadyPlaying`, `notPlaying` were added; the player is `Sendable`. The determinism test lives in ReplayPlayerTests, not `CaveRunTests.testDeterministicReplay`.

Deferred acceptance lines: GameModel integration test; manual record-and-replay of a character path; same-seed hosted outcome check (playing/died, health, position). They need the worker to take one-shots from the snapshot (worker-snapshot-one-shots) or the commands recorded (replay-record-commands). Follow-ups: replay-host-playback, replay-record-commands (contingency), replay-streamed-run-playback.

Showcase: exempt, no visible or behavioural change (library and tests only).

QA skipped: area `replay` is not a visual area; the diff touches only Sources/InputAdapters, Tests/InputAdaptersTests, docs, PLAN.md and Goals, nothing under AppleHost/, Noirpx.xcodeproj/, Sources/GamePresentation/ and no .metal file; the code review APPROVE and the tester PASS give command results for every delivered criterion.

Visual check: not required (`goalq.py visual-required` reports no qa area and no qa path in the diff).

Verification run: ReplayPlayerTests 8 passed (the CaveRun determinism test takes about 0.31 s); ReplayRecorderTests, InputSnapshotTests and CaveRunTests 92 passed, 1 skipped (pre-existing skip); legacy-input check PASS; goalq validate ok; `NOIRPX_WARNING_GATE=1 scripts/checks.sh <worktree> --quick` exit 0 with the warning gate passing (full unit run 3870 passed, 47 skipped; swift-testing 65 passed).

Unverified: the app was not launched, since AppleHost is unchanged and nothing consumes the player yet; no manual record-and-replay through the host was run; no iPhone or performance numbers were taken; the three deferred acceptance lines (GameModel integration test, manual path replay, same-seed host outcome check) are covered by the follow-up goals replay-host-playback, replay-record-commands and replay-streamed-run-playback. Three minor code-review nits were left open: an unwrapped PLAN.md bullet and docs paragraph, and a test comment in ReplayPlayerTests.swift saying "but the run-control ones" although the full snapshot includes `.restart(newSeed: true)`.
