# Architecture Spec: audio-spatial-add-play-tests

## Goal
Add play()-level spatial audio tests exercising the full plumbing through `AudioEngine.play()` with `listenerPosition` set, capturing pan/gain via `router.sink`.

## Contracts

### Test Sink Protocol
- `AudioRouter.sink: (@Sendable (SoundID, Float, Float) -> Void)?` — receives `(soundID, effectiveVolume, pan)` triples from `AudioEngine.drainPending()` in `.skipped` mode.
- Tests inject a thread-safe collector (e.g., `SinkCollector` struct with `NSLock`) via `engine.router.sink = { ... }`.
- `AudioEngine.play()` computes `effectiveVolume = baseVolume * gain` and `pan` synchronously under locks, enqueues `PendingItem`, dispatches to `audioQueue`.
- `drainPending()` runs on `audioQueue`, forwards captured triples to `sink` in `.skipped` mode.
- Tests must await drain completion via polling the **collector count** (not `pendingCount`) with timeout. The existing `drainExpectation` helper must be fixed to use its `expected` parameter.

### Determinism Contracts
- `SpatialAudio.mix` is pure: same inputs → same outputs (verified by `SpatialAudioTests.testDeterminism`).
- `AudioRouter.effectiveVolume` reads under lock: volume at play time is captured.
- `AudioEngine.listenerPosition` read via direct `_listenerPosition` access inside `play()` (no lock; single-threaded set-then-play is sufficient for tests).
- No wall-clock dependencies; `.skipped` mode avoids AVAudioEngine entirely.

### Fixed Async Drain Expectation (Blocking Fix #2)
```swift
private func drainExpectation(on engine: AudioEngine, expected: Int, timeout: TimeInterval = 2.0) async throws {
    let start = CFAbsoluteTimeGetCurrent()
    while CFAbsoluteTimeGetCurrent() - start < timeout {
        try await Task.sleep(nanoseconds: 5_000_000) // 5 ms
        // Must poll the collector count, NOT pendingCount — drainPending() clears pending
        // BEFORE invoking sink, so pendingCount can hit 0 before the sink fires.
        if engine.pendingCount == 0 && self.captured.all.count >= expected { return }
    }
    throw TestError.drainTimeout
}
```
- Polls both `pendingCount == 0` (drain has run) AND `captured.all.count >= expected` (sink has fired).
- Uses the `expected` parameter (was unused).
- 2s timeout with 5ms polls — generous for CI.
- `captured` must be accessible (capture in helper closure or make collector a class with `@unchecked Sendable`).

## Data Flow

```
Test Setup:
  1. Create AudioEngine(engineStartMode: .skipped)
  2. Inject SinkCollector into engine.router.sink
  3. Set volumes: engine.router.setMasterVolume(...), setSfxVolume(...), setMusicVolume(...)
  4. Set listenerPosition: engine.listenerPosition = CellPosition(x: Lx, y: Ly)

Test Execution (per case):
  5. engine.play(AudioEvent.<case>(...position: CellPosition(x: Ex, y: Ey)...))
  6. play() → router.soundID(for:) → baseVolume = router.effectiveVolume(for:)
  7. play() → event.position → listenerPos = _listenerPosition ?? eventPos
  8. play() → SpatialAudio.mix(eventPos, listenerPos) → (pan, gain)
  9. play() → effectiveVolume = baseVolume * gain; enqueue PendingItem(soundID, effectiveVolume, pan)
 10. play() → audioQueue.async { drainPending() }
 11. drainPending() (on audioQueue) → clears pending → router.sink?(soundID, effectiveVolume, pan)

Test Verification:
 12. await drainExpectation(on: engine, expected: 1)
 13. Assert captured.sink triple matches expected (soundID, volume ≈ baseVolume*gain, pan ≈ expectedPan)
```

### Key Implementation Details from AudioEngine.play()
```swift
// Line 210-220: Spatial computation
var pan: Float = 0
var gain: Float = 1
if soundID != .ambientBed, let eventPos = event.position {
    let listenerPos = _listenerPosition ?? eventPos // no listener → at-listener
    let mix = SpatialAudio.mix(eventPos: eventPos, listenerPos: listenerPos)
    pan = mix.pan
    gain = mix.gain
}
let effectiveVolume = baseVolume * gain
```

### SpatialAudio Constants
- `panRadius: Float = 24.0` — pan saturates at ±1.0 beyond this horizontal distance
- `maxDistance: Float = 60.0` — gain = 0 at/beyond this Euclidean distance

### Criterion 9: Descoping Decision
**Decision: Option B — Descope criterion 9.**

Reason: The goal explicitly lists "Non-Goals: Real AVAudioEngine integration tests; Thread Sanitizer tests" — production code changes to unblock a test fall outside the tests-only scope. The dead code in `GameModel.update(at:)` (lines 537-543) should be fixed in a separate goal that makes `currentBundle` optional and adds the test then.

**Record in goal result:** "Criterion 9 covered by code inspection — the branch is dead code (currentBundle never nil). A separate goal should fix `currentBundle` to be optional and make the branch reachable, then add the test."

Deliver 8 tests (criteria 1-8) which are the core "spatial plumbing through play()" scope.

## File Impact

### Add (Test File Only)
- `AppleHostTests/SpatialAudioEngineTests.swift` — new file, ~200–250 lines, one `final class SpatialAudioEngineTests: XCTestCase` with the 8 test methods plus private helpers (`makeEngine()`, `SinkCollector`, `drainExpectation`, `TestError`).

### Reuse (No Changes)
- `AppleHostTests/AudioEngineTests.swift` — existing helpers (`SinkCollector`, `makeEngine` pattern, `drainExpectation` pattern) — copied/adapted to new file.
- `AppleHostTests/SpatialAudioTests.swift` — pure math tests unchanged.

### Must Stay Untouched
- `AppleHost/AudioEngine.swift`, `AppleHost/AudioRouter.swift`, `AppleHost/SpatialAudio.swift`, `AppleHost/GameModel.swift`
- `Sources/SimulationCore/Session/AudioEvent.swift`, `Sources/SimulationCore/Session/AudioPlayback.swift`
- `AppleHostTests/AudioRouterTests.swift`, `AppleHostTests/AudioAssetLoaderTests.swift`
- Xcode project file — verify `AppleHostTests` uses filesystem-synchronized groups; if so, new file auto-picked-up. If not, pbxproj edit needed (rare).

## Test Cases (Mapping to 8 Acceptance Criteria)

| # | Test Method | Listener | Event | Expected pan | Expected gain | Expected captured volume | Notes |
|---|---|---|---|---|---|---|---|
| 1 | `testPlayRightOfListenerPansRight` | (10,10) | `.explosion(center: (34,10), power: 50, tick: 1)` | +1.0 | 0.6 | base(1.0) × 0.6 | dx=24 → at panRadius, right |
| 2 | `testPlayLeftOfListenerPansLeft` | (10,10) | `.explosion(center: (-14,10), power: 50, tick: 1)` | −1.0 | 0.6 | 1.0 × 0.6 | dx=-24 → at panRadius, left |
| 3 | `testPlayAtListenerIsCenteredFullVolume` | (10,10) | `.spellCast(origin: (10,10), spellId: "x", tick: 1)` | 0.0 | 1.0 | base (full) | distance 0 → gain=1 |
| 4 | `testPlayBeyondMaxDistanceIsSilent` | (0,0) | `.explosion(center: (61,0), power: 50, tick: 1)` | +1.0 (saturated) | 0.0 | 0.0 | also assert at (60,0) → gain 0 |
| 5 | `testAmbientBedIgnoresListener` | (10,10) | `.ambientBed(biome: "cave", tick: 1)` | 0.0 | 1.0 | master × music | set music 0.7, master 1.0 → 0.7 |
| 6 | `testPlayNoListenerLegacyCentered` | nil | `.creatureHurt(creatureId: 1, position: (10,10), damage: 1, tick: 1)` | **0.0 (explicit)** | 1.0 | base × 1.0 | fallback `listenerPos = eventPos` |
| 7 | `testGainMultipliesMasterAndSfx` | (0,0) | `.materialContact(material: .water, position: (30,0), intensity: 10, tick: 1)` | 0.0 | 0.5 | master 0.5 × sfx 1.0 × gain 0.5 = **0.25** | dist=30 → gain=0.5 |
| 8 | `testPositionExtractionAllPositionalEvents` | n/a | one of each positional case | per-case | per-case | base × gain | asserts correct `SoundID` + spatial values match independent `SpatialAudio.mix` |

For tests 1–7: play exactly one event per engine, drain, assert `captured.all` has count 1 and the triple matches. Use `accuracy: 0.001` for Float comparisons.

### Test 8 Detail (AudioEvent.position Extraction)
```swift
func testPositionExtractionAllPositionalEvents() {
    let events: [AudioEvent] = [
        .explosion(center: CellPosition(x: 5, y: 5), power: 100, tick: 1),
        .spellCast(origin: CellPosition(x: 10, y: 0), spellId: "fireball", tick: 2),
        .creatureHurt(creatureId: 1, position: CellPosition(x: 0, y: 20), damage: 5, tick: 3),
        .creatureDeath(creatureId: 2, position: CellPosition(x: -10, y: 0), tick: 4),
        .materialContact(material: .water, position: CellPosition(x: 24, y: 0), intensity: 10, tick: 5),
    ]
    for event in events {
        let pos = event.position
        XCTAssertNotNil(pos, "\(event) must have a position")
        // Also verify the SoundID mapping
        let soundID = AudioRouter(storage: InMemoryAudioSettingsStorage()).soundID(for: event)
        // Compare against SpatialAudio.mix at a fixed listener
        let listener = CellPosition(x: 0, y: 0)
        let expectedMix = SpatialAudio.mix(eventPos: pos!, listenerPos: listener)
        // ... assert pan/gain when played with this listener
    }
    // ambientBed returns nil
    XCTAssertNil(AudioEvent.ambientBed(biome: "cave", tick: 1).position)
}
```

## Risks & Mitigations

| Risk | Mitigation |
|------|------------|
| Async drain flakiness (sink race) | Fixed `drainExpectation` polls collector count, not `pendingCount`; 2s timeout; proven by 5 existing tests in `AudioEngineTests` |
| Test isolation | Each test creates fresh `AudioEngine` and `SinkCollector`; no shared state |
| Volume computation precision | Use `accuracy: 0.001` (matching existing tests) |
| Listener position not read due to concurrent mutation | Tests are single-threaded set-then-play; `play()` reads `_listenerPosition` once; no lock needed for tests |
| `ambientBed` bypasses spatial math | Code explicitly checks `soundID != .ambientBed` — test verifies pan=0, gain=1 regardless of listener |
| Future `AudioEvent` cases missed | Test 8 mirrors the 5-case switch in `AudioEngine.play()` — future cases force compile error here too |

## Verification Plan

| AC | Test | Command |
|---|---|---|
| 1–8 | `SpatialAudioEngineTests` methods 1–8 | `xcodebuild test -scheme Noirpx -destination 'platform=macOS' -only-testing:NoirpxTests/SpatialAudioEngineTests` |
| All new tests pass on macOS (xcodebuild) | Full new class green | Above + full suite spot check |
| Deterministic | Run filter 10×: `for i in $(seq 10); do xcodebuild test ... -only-testing:NoirpxTests/SpatialAudioEngineTests; done` — zero flakes | Loop |
| Full suite no regression | `xcodebuild test -scheme Noirpx -destination 'platform=macOS' -parallel-testing-enabled YES` and `./scripts/checks.sh /Users/nora/Noirpx-worktrees/audio-spatial-add-play-tests --quick` | README commands |
| Build | `xcodebuild -project Noirpx.xcodeproj -scheme Noirpx -configuration Debug -destination 'platform=macOS,arch=arm64' -derivedDataPath DerivedData/mac CODE_SIGNING_ALLOWED=NO build` | README |

**Note:** SwiftPM (`swift test`) does NOT run `AppleHostTests` — they exist only in the Xcode project. The acceptance criterion "pass on SwiftPM" is N/A for these tests; only xcodebuild applies.

## Spec Approval
This spec addresses the reviewer's blocking/major issues:
- Fixed `drainExpectation` race (poll collector, use `expected`).
- Descoped criterion 9 per PO decision (Option B).
- Corrected SwiftPM commands to xcodebuild-only.
- Removed incorrect lock claim for `_listenerPosition` read.

Ready for implementation.