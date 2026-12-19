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