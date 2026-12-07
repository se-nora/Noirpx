---
id: audio-assets-music-layers-tests
title: Dual-layer, crossfade, ducking, determinism tests
status: inprogress
priority: 30
complexity: 3
track: noita
depends: [audio-assets-music-layers-engine-crossfade]
blocked-by: []
areas: [audio]
group: audio-engine
---

## Why

Verify all acceptance criteria; prevent regressions. Tests capture the exact behavior expected from the implementation.

## Scope

New test file: `AppleHostTests/AudioEngineMusicLayersTests.swift`

Tests to implement:

1. **`testDualLayerPlayback()`**
   - Play `.ambientBed(biome: "Mossy Surface", tick: 1)`
   - Verify both layers play (sink receives two entries for same biome)
   - Base layer gain = 1.0 (within tolerance)
   - Layer1 gain = 0.0 (within tolerance)
   - Gains are independent (changing one doesn't affect the other)

2. **`testCrossfadeCurve()`**
   - Start biome A, wait for drain
   - Trigger biome B via `.ambientBed(biome: "Collapsed Mine", tick: N)`
   - Sample sink output at 0, 0.5, 1.0, 1.5, 2.0 s intervals (advance simulation ticks / call drainPending)
   - Verify equal-power: `baseGain² + layer1Gain² ≈ 1.0` at all samples
   - Verify base: 1.0 → 0.0, layer1: 0.0 → 1.0

3. **`testDuckingAffectsBothLayers()`**
   - Set `musicVolume = 0.2` via router
   - Play ambient bed
   - Verify both layers attenuated by 0.2× (gain × 0.2)
   - Restore `musicVolume = 1.0`, verify both layers recover

4. **`testDeterministicCrossfade()`**
   - Run biome sequence: Surface → Mine → Coal → Flooded → Surface
   - Capture sink output (soundID, volume, pan) for each drain
   - Run same sequence again with fresh engine (same seed if applicable)
   - Verify buffers are identical (byte-for-byte or within floating-point tolerance)

5. **`testRapidTransition()`**
   - Trigger biome transitions A→B→C within < 1 s (3 rapid `.ambientBed` events)
   - Verify no crash
   - Final biome C plays at full gain (base=1, layer1=0)

## Acceptance

- All 5 tests pass in CI (`swift test --parallel -c release`)
- Existing `AudioEngineTests` and `AudioRouterTests` still pass
- No flaky tests (deterministic timing via `drainExpectation` pattern)

## Non-Goals

- Real AVAudioEngine integration tests (use `.skipped` mode)
- Thread Sanitizer tests
- Physical device audio listening

## Result