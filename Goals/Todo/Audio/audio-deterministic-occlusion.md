---
id: audio-deterministic-occlusion
title: Deterministic audio — occlusion gain during deterministic mixing
status: todo
priority: 31
complexity: 3
track: noita
depends: [audio-deterministic-core, audio-occlusion-interface]
blocked-by: []
areas: [audio, host, test]
group: audio-engine
---

## Why

Once `audio-deterministic-core` provides the fixed-buffer deterministic renderer and `audio-occlusion-interface` provides `WorldProvider` + `occlusionGain`, occlusion gain must be applied during deterministic mixing so replay-verified buffers reflect sound blocking. This slice wires occlusion into the deterministic mixer without touching the `.real` path.

## Scope

**Files to change:**

1. `Sources/AppleHost/AudioEngine.swift`:
   - In `.deterministic` mode `drainPending()`, multiply each `PendingItem` gain by `occlusionGain(eventPos:listenerPos:)` before mixing into deterministic buffer
   - Uses injected `WorldProvider`; `worldProvider == nil` → `occlusionGain == 1.0` (running app unchanged)
   - Ray length bounded to `maxDistance = 60` cells

2. `Sources/AppleHost/AudioEngine.swift` — `WorldProvider` protocol and `weak var worldProvider` are added by `audio-occlusion-interface`; this goal consumes them in deterministic mode only

3. `AppleHostTests/AudioEngineDeterministicOcclusionTests.swift` — new test file:
   - `worldProvider == nil` → occlusionGain == 1.0, buffer amplitude unchanged
   - Mock provider with 1/2/3 occluding cells → buffer amplitude scaled by `0.5 / 0.25 / 0.125`
   - Same-cell event/listener → occlusionGain == 1.0
   - Negative coordinates → correct DDA steps
   - Bit-identical: identical occluder layout → identical buffer; different layout → different buffer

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
- Real-time occlusion on `.real` path

## Result