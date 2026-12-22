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

## Result

Most of the listed input tests already existed. Added:
`CaveRunTests.testDeterministicReplay` now records run A with `ReplayRecorder`
and drives run B only from `ReplayPlayer.nextSnapshot()` (seeds 1 and 42);
`SimulationCoreTests` depends on `InputAdapters`.

The goal names `SimulationWorkerTests` and `GameModelTests`, which do not exist.
The real classes are `SimulationWorkerInputTests` and
`GameModelInputAdapterTests` in `AppleHostTests`, run through `xcodebuild`.

- `NOIRPX_SLOW_TESTS=1`, filter `CaveRunTests/testDeterministicReplay`:
  4 passed, 0 skipped. With run B fed empty input, 1 failed, 3 passed.
  The position comparison caught it: the simulation snapshot digest does not
  cover the player character.
- Filter `^InputAdaptersTests\.` (release): 142 passed.
- `InputAdapters` line coverage from those tests alone: 1055 of 1072 lines,
  98.4%. `swift test --enable-code-coverage --scratch-path .build/coverage
  --filter '^InputAdaptersTests\.'`, then the `Sources/InputAdapters/` line
  summaries of `.build/coverage/out/Products/Debug/codecov/Noirpx.json`.

QA on the final test file:

- `NOIRPX_SLOW_TESTS=1 python3 scripts/run-unit-tests.py -c release --filter
  'CaveRunTests/testDeterministicReplay' --scratch-path .build`: exit 0,
  `xctest: 4 passed` of 4 listed, none failed or skipped.
- `scripts/checks.sh <worktree> --quick`: exit 0. `xctest: 4340 passed, 49
  skipped`, `swift-testing: 65 tests passed`, `warning-gate: PASS, 0
  warning(s)` for the package release build (no app builds in this run).

Hosted (`xcodebuild test-without-building`, macOS Debug, the two classes only):
`GameModelInputAdapterTests` 31 executed, 0 failures;
`SimulationWorkerInputTests` 7 executed, 0 failures.

The end-to-end replay only walks and falls; health and outcome are recorded
but not compared between the two runs.

No showcase scenario: tests only. Unverified: iOS coverage (iOS-only sources
are not compiled on macOS).
