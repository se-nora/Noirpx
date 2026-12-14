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

Once `audio-deterministic-core` provides the fixed-buffer deterministic renderer and `audio-occlusion-interface` provides `WorldProvider` + `occlusionGain` (which already applies occlusion at play time in non-deterministic modes including `.real`), occlusion gain must be applied at play time during deterministic mixing so replay-verified buffers reflect sound blocking. This slice extends the existing play-time occlusion design to `.deterministic` mode while preserving the existing `.real` path behavior.

## Scope

**Files to change:**

1. `Sources/AppleHost/AudioEngine.swift`:
   - In `play()`, compute both spatial gain AND occlusion at **play time** using play-time listener position and `worldProvider`. Bake the combined gain into `PendingItem.volume`. `worldProvider == nil` → occlusion factor 1.0. The 60-cell bound (`SpatialAudio.maxDistance`) is enforced at play time via spatial gain = 0: if play-time distance >= 60, the item is silenced before occlusion is considered.
   - `drainPending()` mixes `item.volume` as-is without re-reading the provider or listener. This guarantees deterministic output regardless of when drain runs or if listener/provider changes between play and drain.

2. `Sources/AppleHost/AudioEngine.swift` — `WorldProvider` protocol and `worldProvider` var are added by `audio-occlusion-interface`; this goal makes `.deterministic` mode use them at play time (like non-deterministic modes already do), and `drainPending()` reads neither provider nor listener.

3. `AppleHostTests/AudioEngineDeterministicOcclusionTests.swift` — new test file:
   - `worldProvider == nil` → occlusion factor 1.0, buffer amplitude unchanged
   - Mock provider with 1/2/3 occluding cells at **play time** → occlusion factor `0.5 / 0.25 / 0.125` (buffer amplitude includes spatial gain)
   - Same-cell event/listener → occlusion factor 1.0
   - Negative coordinates → correct DDA steps
   - Bit-identical: identical occluder layout at play time → identical buffer; different layout → different buffer
   - Drain-time listener/provider changes do not affect output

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