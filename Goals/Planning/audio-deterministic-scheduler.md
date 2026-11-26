---
id: audio-deterministic-scheduler
title: Deterministic audio scheduler — bit-identical buffer rendering
status: planning
priority: 34
track: noita
depends: [audio-host-engine, audio-spatial-3d-doppler, audio-occlusion-stub]
blocked-by: []
areas: [audio, host, test]
group: audio-engine
---

## Why

Replay verification requires that identical event sequences produce identical audio output. The current `.skipped` mode captures `(soundID, volume, pan)` triples but the real engine uses `AVAudioEngine` with non-deterministic thread timing. A deterministic mode renders directly to a fixed `AVAudioPCMBuffer` at 44.1 kHz on the audio queue, enabling bit-identical comparison.

## Scope

- **AudioEngine.EngineStartMode** (`Sources/AppleHost/AudioEngine.swift`):
  - Add `.deterministic` case alongside `.real` and `.skipped`
  - In `.deterministic`: no `AVAudioEngine` start; allocate a fixed `AVAudioPCMBuffer` (e.g., 44100 frames = 1 second at 44.1 kHz, mono float32)
  - `drainPending()`: instead of scheduling on players, mix directly into the deterministic buffer at sample-accurate positions
  - Mixing: for each `PendingItem`, compute sample offset = `tick * samplesPerTick` (60 Hz → 735 samples/tick); add buffer * volume * pan (L/R) into deterministic buffer
  - Provide `func renderDeterministicBuffer() -> AVAudioPCMBuffer` for test capture
- **AudioEngine** init: accept `samplesPerTick: Int = 735` (configurable for tests)
- **Tests** (`AppleHostTests/AudioEngineDeterministicTests.swift`):
  - Identical 1000-event sequence → identical buffer (byte-for-byte `memcmp`)
  - Different event order → different buffer
  - Doppler + occlusion + pan/gain all reflected in buffer
  - Buffer wraps correctly (ring buffer or growing buffer with tick index)
- **AudioRouter.sink** in `.deterministic` mode: capture `(soundID, volume, pan, tick, dopplerShift)` for verification

Out of scope: Real-time `AVAudioEngine` path (`.real` mode unchanged), multi-threaded mixing, sample-rate conversion, multi-channel output.

## Acceptance

- `AudioEngine(engineStartMode: .deterministic)` initializes without `AVAudioEngine.start()`
- `drainPending()` mixes into deterministic buffer at correct sample positions
- Test: 1000 events (explosions, spells, ambient) → two runs produce identical `Data` from buffer (`memcmp` = 0)
- Test: swap two events → buffers differ
- Doppler shift audible in buffer (verify via FFT or sample comparison at known shift)
- Occlusion gain reflected in buffer amplitude
- `swift test --parallel -c release` green; `xcodebuild` macOS Debug green

## Non-Goals

- Bit-identical across Swift versions / architectures (document as non-goal)
- Real-time playback from deterministic buffer
- Variable sample rates (fixed 44.1 kHz)
- Stereo panning in buffer (mono + pan metadata is sufficient for verification)

## Result