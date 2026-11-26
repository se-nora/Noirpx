---
id: integration-tests
title: Add InputAdaptersTests; update CaveRunTests replay test
status: todo
priority: 44
track: test
depends: [replay-player, caverun-advance-signature]
blocked-by: []
areas: [test]
group: input-controls-core
---

## Why

The input-controls-core slice requires comprehensive unit and integration tests to verify deterministic replay, adapter correctness, and simulation integration.

## Scope

1. **New test target**: `Tests/InputAdaptersTests/` (add to `Package.swift` test targets)
   - `InputMapperTests.swift` — but we don't have InputMapper; adapters produce snapshots directly
   - Better: `KeyboardMouseAdapterTests.swift`, `TouchAdapterTests.swift`, `GamepadAdapterTests.swift`
   - `ReplayRecorderTests.swift`, `ReplayPlayerTests.swift`
   - `BindingStoreTests.swift`
   - `InputSnapshotTests.swift` (Codable round-trip)

2. **Unit tests for adapters**:
   - `testKeyboardMouseAdapter_moveX` — left → -1, right → 1, both → 0
   - `testKeyboardMouseAdapter_jumpEdge` — press edge, hold level
   - `testTouchAdapter_dragPaint` — drag → paintHeld, paintCell updates
   - `testTouchAdapter_longPressCast` — hold > 0.35s → castHeld, castAim follows
   - `testGamepadAdapter_stub` — zeroed snapshot, deadZone exposed

3. **Replay tests**:
   - `testReplayRecorder_roundtrip` — record 100 ticks → valid JSON Lines
   - `testReplayPlayer_roundtrip` — playback produces identical snapshot sequence
   - `testReplayPlayer_errors` — malformed JSON, version mismatch, missing file

4. **Integration tests** (existing, extended):
   - `CaveRunTests.testDeterministicReplay` — feed recorded `InputSnapshot` via `ReplayPlayer` → verify final snapshot digest matches
   - `SimulationWorkerTests` — mock `InputAdapter` → verify `writeInput` → `advanceRun` extracts correct fields
   - `GameModelTests` — verify `update()` calls `adapter.poll()` → `worker.writeInput()`

5. **Package.swift update**:
   - Add `.testTarget(name: "InputAdaptersTests", dependencies: ["InputAdapters", "SimulationCore", "GamePresentation"])`

## Acceptance

- `swift test --filter "InputAdapters"` passes all new tests
- `swift test --filter "CaveRunTests/testDeterministicReplay"` passes with replay
- `swift test --filter "SimulationWorkerTests"` passes with mock adapter
- `swift test --filter "GameModelTests"` passes with adapter integration
- `scripts/checks.sh --quick` passes (build, default-tier tests, no new warnings)
- Code coverage for `InputAdapters` module > 80%