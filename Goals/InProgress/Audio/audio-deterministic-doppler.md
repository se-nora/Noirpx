---
id: audio-deterministic-doppler
title: Deterministic audio — Doppler shift during deterministic mixing
status: inprogress
priority: 30
complexity: 6
track: noita
depends: [audio-deterministic-core, audio-spatial-3d-doppler]
blocked-by: []
areas: [audio, host, test]
runner: claude
group: audio
---

## Why

Once `audio-deterministic-core` provides the fixed-buffer deterministic renderer and `audio-spatial-3d-doppler` provides the `Mix3D` rate (pan, gain, dopplerShift), Doppler pitch shift must be applied during deterministic mixing so replay-verified buffers reflect spatial motion. This slice wires the Doppler rate into the deterministic mixer without touching the `.real` path.

## Scope

**Files to change:**

1. `Sources/AppleHost/AudioEngine.swift`:
   - In `.deterministic` mode `drainPending()`, read `SpatialAudio.mix3D` rate for each `PendingItem` and apply dopplerShift pitch shift during buffer mixing (resample/adjust playback rate per event)
   - Sink `dopplerShift` field now reflects actual shift applied (non-zero when listener/source relative velocity is non-zero)

2. `Sources/AppleHost/SpatialAudio.swift` (no new API — consumes `Mix3D.rate` / `dopplerShift` already produced by `audio-spatial-3d-doppler`)

3. `AppleHostTests/AudioEngineDeterministicDopplerTests.swift` — new test file:
   - Known relative velocity → dopplerShift ≠ 0 in deterministic buffer sink
   - Same position, no velocity → dopplerShift == 0
   - Bit-identical: identical velocity sequence → identical buffer; different velocity → different buffer
   - Mix with occlusion → dopplerShift and occlusionGain both present

**Dependency note:** `audio-spatial-3d-doppler` (Todo, priority 28) must be merged before this goal can merge. Both share `areas: [audio, host]` so they serialize on main anyway.

## Acceptance

- `SpatialAudio.mix3D` rate / dopplerShift read during deterministic mixing
- dopplerShift == 0 when no relative velocity; ≠ 0 when listener/source move toward/away
- Bit-identical output for identical event + velocity sequences
- dopplerShift reflected in sink capture `(soundID, volume, pan, tick, dopplerShift)`
- `swift test --parallel -c release` green; `xcodebuild` macOS Debug green

## Non-Goals

- True 3D audio / AVAudioEnvironmentNode (documented non-goal in INTERFACES.md host-and-input)
- Real-time Doppler on `.real` path
- Frequency-dependent Doppler (fixed rate multiplier)
- Changing `audio-spatial-3d-doppler` API — consumes its existing `Mix3D`

## Result