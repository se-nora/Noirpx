---
id: spatial-audio-engine-tests-fix
title: Fix SpatialAudioEngineTests — materialContact intensity scaling not accounted for in test
status: inprogress
priority: 1
track: audio
depends: []
blocked-by: []
areas: [audio]
---

## Why

`SpatialAudioEngineTests.testPositionExtractionAllPositionalEvents` fails on the `materialContact` case:

```
XCTAssertEqualWithAccuracy failed: ("0.023529414") is not equal to ("0.6") +/- ("0.001")
```

Root cause: `AudioEngine.play()` applies `intensityScale = Float(intensity) / 255.0` specifically for `.materialContact` events (line 372-373 in `AudioEngine.swift`). The test creates a materialContact with `intensity: 10`, so effective volume = `baseVolume * gain * (10/255)` ≈ 0.0235, but the test expects `expectedMix.gain` (0.6) without the intensity factor.

All other event types (explosion, spellCast, creatureHurt, creatureDeath) don't have intensity scaling and pass.

## Scope

**File to fix:**
- `AppleHostTests/SpatialAudioEngineTests.swift` — line 226: change `intensity: 10` to `intensity: 255` (max) so intensityScale = 1.0, OR update the expectation at line 274-275 to multiply by `Float(intensity)/255.0`

**Preferred fix:** Use `intensity: 255` in the test event (line 226) so the test validates spatial gain without intensity attenuation. This matches the intent: "Test spatial values match independent SpatialAudio.mix computation."

## Acceptance

- `swift test --filter SpatialAudioEngineTests` passes all 8 tests
- No behavior change in production code — only test expectation fixed
- `materialContact` with intensity < 255 still correctly attenuates in-game

## Verification

```bash
cd /Users/nora/Noirpx-worktrees/integration-main && xcodebuild test -project Noirpx.xcodeproj -scheme Noirpx -destination 'platform=macOS' -only-testing:AppleHostTests/SpatialAudioEngineTests
```

All 8 tests should pass.

## Result

Fixed two failing `SpatialAudioEngineTests` by updating `materialContact` test events from `intensity: 10` to `intensity: 255` (lines 207, 226 in `AppleHostTests/SpatialAudioEngineTests.swift`). This makes `intensityScale = 1.0` in `AudioEngine.play()`, aligning captured volume with spatial gain assertions.

**Verified**: xcodebuild test — 8/8 tests pass, 0 failures. Production `AudioEngine.swift` unchanged; `materialContact` attenuation for `intensity < 255` preserved by construction (no source change).

**Unverified dimensions**: `swift test` runner not applicable (AppleHostTests is Xcode-only target, not in Package.swift); in-game attenuation not directly measured (no physical-device or manual test run).
