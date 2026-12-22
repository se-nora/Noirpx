---
id: integration-tests
title: Add InputAdaptersTests; update CaveRunTests replay test
status: inprogress
priority: 44
complexity: 5
track: test
depends: [replay-player, caverun-advance-signature, gamemodel-adapter]
blocked-by: []
areas: [test]
runner: claude
group: input-controls-core
---

## Why

The input-controls-core slice requires comprehensive unit and integration tests to verify deterministic replay, adapter correctness, and simulation integration.

## Scope

1. **New test target**: `Tests/InputAdaptersTests/` (add to `Package.swift` test targets)
   - `KeyboardMouseAdapterTests.swift`, `TouchAdapterTests.swift`, `GamepadAdapterTests.swift`
   - `ReplayRecorderTests.swift`, `ReplayPlayerTests.swift`
   - `BindingStoreTests.swift`
   - `InputSnapshotTests.swift` (Codable round-trip)

2. **Unit tests for adapters**:
   - `testKeyboardMouseAdapter_horizontal` — left key → -1, right → 1, both → 0 (cancel)
   - `testKeyboardMouseAdapter_jumpEdge` — press → `jump` one tick, hold → `heldJump`
   - `testKeyboardMouseAdapter_paintClick` — left click → `paintClicks` one entry
   - `testTouchAdapter_dragPaint` — drag → `paintHeld = true`, `paintCell` updates
   - `testTouchAdapter_longPressCast` — hold > 0.35s → `castHeld = true`, `castAim` follows finger
   - `testTouchAdapter_horizontal` — left third → -1, right third → 1, both → 0
   - `testGamepadAdapter_stub` — zeroed snapshot, deadZone exposed

3. **Replay tests**:
   - `testReplayRecorder_roundtrip` — record 100 ticks → valid JSON Lines
   - `testReplayPlayer_roundtrip` — playback produces identical `InputSnapshot` sequence
   - `testReplayPlayer_errors` — malformed JSON, version mismatch, missing file

4. **Integration tests** (existing, extended):
   - `CaveRunTests.testDeterministicReplay` — feed recorded `InputSnapshot` via `ReplayPlayer` → verify final snapshot digest matches
   - `SimulationWorkerTests` — mock `InputAdapter` → verify `writeInput` → `advanceRun` extracts correct fields
   - `GameModelTests` — verify `update()` calls `adapter.tick(previous:)` → `worker.writeInput()`

5. **Package.swift update**:
   - Add `.testTarget(name: "InputAdaptersTests", dependencies: ["InputAdapters", "SimulationCore", "GamePresentation"])`

## Acceptance

- `swift test --filter "InputAdapters"` passes all new tests
- `swift test --filter "CaveRunTests/testDeterministicReplay"` passes with replay
- `swift test --filter "SimulationWorkerTests"` passes with mock adapter
- `swift test --filter "GameModelTests"` passes with adapter integration
- `scripts/checks.sh --quick` passes (build, default-tier tests, no new warnings)
- Code coverage for `InputAdapters` module > 80%