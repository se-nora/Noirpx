---
id: audio-deterministic-occlusion
title: Deterministic audio — occlusion gain during deterministic mixing
status: inprogress
priority: 31
complexity: 3
track: noita
depends: [audio-deterministic-core, audio-occlusion-interface]
blocked-by: []
areas: [audio, host, test]
group: audio
---

## Why

Once `audio-deterministic-core` provides the fixed-buffer deterministic renderer and `audio-occlusion-interface` provides `WorldProvider` + `occlusionGain` (which applies occlusion at play time in non-deterministic modes including `.real`), occlusion gain must be deferred to `drainPending()` for `.deterministic` mode so replay-verified buffers reflect drain-time sound blocking identically across runs. This slice implements drain-time occlusion for `.deterministic` mode while preserving the existing play-time occlusion path for `.real` and `.skipped` modes.

## Scope

**Files to change:**

1. `Sources/AppleHost/AudioEngine.swift`:
   - In `play()`, `.deterministic` mode computes only spatial gain (pan + distance attenuation, no Doppler, no occlusion) using the play-time listener. Non-deterministic modes (`.real`, `.skipped`) compute full 3D mix with Doppler and apply occlusion at play time using the live provider.
   - `drainPending()` reads `worldProvider` and `listenerPosition` once per batch and applies occlusion gain for `.deterministic` items using the drain-time listener position. Non-deterministic items skip occlusion at drain (already baked at play time). The 60-cell bound (`SpatialAudio.maxDistance`) is enforced at drain time: if drain-time distance >= 60, the item is silenced and occlusion is skipped.
   - `PendingItem` stores play-time spatial gain in `volume`; occlusion factor is applied at drain time by multiplying `item.volume`.

2. `AppleHostTests/AudioEngineDeterministicOcclusionTests.swift` — test file:
   - `worldProvider == nil` → occlusion factor 1.0, buffer amplitude unchanged
   - Mock provider with 1/2/3 occluding cells → occlusion factor `0.5 / 0.25 / 0.125` at drain time
   - Same-cell event/listener → occlusion factor 1.0
   - Negative coordinates → correct DDA steps
   - Bit-identical: identical occluder layout → identical buffer; different layout → different buffer
   - Drain-time listener/provider changes are reflected in output (listener move changes drain-time occlusion)

**Dependency note:** `audio-occlusion-interface` (Todo, priority 28) must be merged before this goal can merge. Both share `areas: [audio, host]` so they serialize on main anyway.

## Acceptance

- `worldProvider == nil` → occlusionGain == 1.0 in deterministic mix
- Mock provider: 1 occluder → gain `0.5 ± 0.001`; 2 → `0.25`; 3 → `0.125`
- Same-cell → `1.0`; negative coords → correct DDA
- Bit-identical output for identical occluder layouts
- `swift test --parallel -c release` green; `xcodebuild` macOS Debug green

## Non-Goals

- Live `Simulation` grid wiring (separate goal `audio-occlusion-live-wiring`)
- Frequency-dependent attenuation
- Per-material tunable attenuation (fixed 0.5 constant)
- Live `Simulation` grid wiring for `.real` path occlusion (separate goal `audio-occlusion-live-wiring`)

## Result