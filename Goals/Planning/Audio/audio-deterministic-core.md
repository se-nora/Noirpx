---
id: audio-deterministic-core
title: Deterministic audio core — fixed buffer, sample-accurate drain, bit-identical tests
status: planning
priority: 28
complexity: 7
track: noita
depends: [audio-host-engine]
blocked-by: []
areas: [audio, host, test]
runner: claude
group: audio
---

## Why

Replay verification requires that identical event sequences produce identical audio output. The current `.skipped` mode captures `(soundID, volume, pan)` triples but the real engine uses `AVAudioEngine` with non-deterministic thread timing. A deterministic mode renders directly to a fixed `AVAudioPCMBuffer` at 44.1 kHz on the audio queue, enabling bit-identical comparison. This is the infrastructure slice — Doppler and occlusion are separate consumers.

## Scope

**Files to change:**

1. `Sources/AppleHost/AudioEngine.swift` — add `.deterministic` to `EngineStartMode`:
   - New case: `.deterministic(samplesPerTick: Int = 735)` (default 44100 / 60 = 735)
   - In `.deterministic`: no `AVAudioEngine.start()`; allocate a fixed `AVAudioPCMBuffer` (e.g., 44100 frames = 1 second at 44.1 kHz, mono float32; grows on wrap with tick index)
   - `drainPending()`: instead of scheduling on players, mix directly into the deterministic buffer at sample-accurate positions
   - Mixing: for each `PendingItem`, compute sample offset = `tick * samplesPerTick`; add `buffer * volume * pan` (L/R split) into deterministic buffer
   - Provide `func renderDeterministicBuffer() -> AVAudioPCMBuffer` for test capture
   - `samplesPerTick` configurable via init parameter (tests can use 800 for 48 kHz / 60 Hz)
   - When buffer wraps, either grow or ring-buffer with tick index in metadata

2. `Sources/AppleHost/AudioRouter.swift` — sink signature in `.deterministic` mode:
   - Current sink: `(@Sendable (SoundID, Float, Float) -> Void)?` (soundID, volume, pan)
   - In `.deterministic`: capture `(soundID, volume, pan, tick: Int, dopplerShift: Float)` — `dopplerShift == 0` until Doppler lands
   - Sink is optional; `nil` means no trace capture

3. `AppleHostTests/AudioEngineDeterministicTests.swift` — new test file:
   - Identical 1000-event sequence → identical buffer (byte-for-byte `memcmp` on `buffer.toData()`)
   - Different event order → different buffer
   - Swap two events → buffers differ
   - Buffer wraps/grows correctly (verify tick positions in captured data)
   - `samplesPerTick` configurable: test with 735 (44.1k) and 800 (48k)
   - No audio hardware needed — pure buffer comparison

**Cross-ref note for `audio-deterministic-doppler`:** When that goal lands, it will read `SpatialAudio.mix3D` rate and apply pitch shift during deterministic mixing. The `dopplerShift` field in the sink will become non-zero.

**Cross-ref note for `audio-deterministic-occlusion`:** When that goal lands, it will multiply `occlusionGain` into the gain before mixing into deterministic buffer.

## Acceptance

- `AudioEngine(engineStartMode: .deterministic(samplesPerTick: 735))` initializes without `AVAudioEngine.start()`
- `drainPending()` mixes into deterministic buffer at correct sample positions (tick × samplesPerTick)
- Test: 1000 events (explosions, spells, ambient) → two runs produce identical `Data` from buffer (`memcmp` = 0)
- Test: swap two events → buffers differ
- Test: `samplesPerTick = 800` produces correct stride
- Sink captures `(soundID, volume, pan, tick, dopplerShift)` with `dopplerShift == 0`
- `swift test --parallel -c release` green (new tests run under swift test; AppleHostTests are xcodebuild-only but deterministic buffer tests can be in SimulationCoreTests if needed — see test strategy note)
- `xcodebuild` macOS Debug green

## Non-Goals

- Real-time `AVAudioEngine` path (`.real` mode unchanged)
- Bit-identical across Swift versions / architectures (documented non-goal)
- Real-time playback from deterministic buffer
- Variable sample rates (fixed 44.1 kHz default, configurable `samplesPerTick` for test flexibility)
- Stereo panning in buffer (mono + pan metadata is sufficient for verification)
- Doppler shift (handled by `audio-deterministic-doppler`)
- Occlusion gain (handled by `audio-deterministic-occlusion`)

## Rewrite before dispatch
The goal names a wrong source path and test target, and asks for both stereo and mono. Its worktree holds uncommitted work: resume it.
Fix this, then remove this section, before moving the goal to Todo.

## Result