---
id: audio-deterministic-scheduler
title: Deterministic audio scheduler — bit-identical buffer rendering
status: todo
priority: 28
complexity: 2
track: noita
depends: [audio-deterministic-core, audio-deterministic-doppler, audio-deterministic-occlusion]
blocked-by: []
areas: [audio, host, test]
group: audio-engine
---

## Why

Replay verification requires that identical event sequences produce identical audio output. The current `.skipped` mode captures `(soundID, volume, pan)` triples but the real engine uses `AVAudioEngine` with non-deterministic thread timing. A deterministic mode renders directly to a fixed `AVAudioPCMBuffer` at 44.1 kHz on the audio queue, enabling bit-identical comparison. This parent goal tracks three sequential slices: core deterministic rendering, Doppler shift, and occlusion gain.

## Scope

Parent umbrella goal. Sub-goals deliver:

- `audio-deterministic-core` — `.deterministic` EngineStartMode, fixed 44.1 kHz buffer, sample-accurate drain, `renderDeterministicBuffer()`, bit-identical tests. Depends only on `audio-host-engine` (merged).
- `audio-deterministic-doppler` — Doppler pitch shift applied during deterministic mixing, reading `SpatialAudio.mix3D` rate. Depends on `audio-deterministic-core` + `audio-spatial-3d-doppler`.
- `audio-deterministic-occlusion` — occlusion gain applied during deterministic mixing via `WorldProvider`. Depends on `audio-deterministic-core` + `audio-occlusion-interface`.

The simulation core defines the contract only; it never plays sound. The Apple host implements playback. Rendering, UI, and simulation never mutate audio state; audio consumes game state only.

## Acceptance

All sub-goals merged and passing their acceptance criteria:

- `AudioEngine(engineStartMode: .deterministic)` initializes without `AVAudioEngine.start()`
- `drainPending()` mixes into deterministic buffer at correct sample positions
- Bit-identical output for identical event sequences (memcmp = 0)
- Doppler and occlusion gain reflected in deterministic buffer amplitude
- `swift test --parallel -c release` green; `xcodebuild` macOS Debug green

## Non-Goals

- Real-time `AVAudioEngine` path (`.real` mode unchanged)
- Bit-identical across Swift versions / architectures (documented non-goal)
- Real-time playback from deterministic buffer
- Variable sample rates (fixed 44.1 kHz)
- Stereo panning in buffer (mono + pan metadata is sufficient for verification)

## Result
