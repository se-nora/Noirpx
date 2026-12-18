---
id: audio-occlusion-stub
title: Audio occlusion — material-grid raycast interface
status: inprogress
priority: 28
complexity: 2
track: noita
depends: [audio-occlusion-interface, audio-occlusion-live-wiring]
blocked-by: []
areas: [audio, host, world]
group: audio-engine
---

## Why

Sounds should be attenuated by solid materials between the source and listener. This requires a raycast through the material grid. The full feature is delivered in two vertical slices: (1) the pure interface, DDA math, and `AudioEngine.play()` multiply with a test provider (no behavior change in the app); (2) the worker-thread wiring that connects the live `Simulation` grid so occlusion is audible in the real cave. This umbrella goal tracks both; `audio-engine-foundation` and `audio-deterministic-scheduler` depend on the complete feature.

## Scope

**Sub-goals (delivered in order):**

1. `audio-occlusion-interface` — Protocol `WorldProvider`, pure `occludesAudio`, DDA `occlusionGain`, multiplication in `play()`, unit/integration tests with mock provider. `worldProvider == nil` → gain 1.0 (stub). No behavior change in the running app.

2. `audio-occlusion-live-wiring` — `SimulationWorker` sets/clears `audioEngine.worldProvider = run.simulation` per tick; `Simulation` conforms to `WorldProvider` via extension; integration test through the worker. Turns occlusion on in the real app.

**Out of scope for both slices:**
- Frequency-dependent attenuation
- Non-solid material attenuation (water, lava, sand)
- Diffraction around corners
- Reverb/ambient occlusion
- Optimized raycast (DDA is correct; Bresenham is a future optimization)

## Acceptance

- Both sub-goals merged and passing their acceptance criteria.
- The running app attenuates sounds behind `.solid`, `.sanctuaryWall`, `.crystal`, `.gold` walls (verify manually or via integration test).
- No regression to existing audio tests (pan, distance, volume, ambientBed).

## Non-Goals

- True 3D spatial audio / HRTF / `AVAudioEnvironmentNode`
- Doppler (handled by `audio-spatial-3d-doppler`)
- Listener smoothing (handled by `audio-listener-camera-smooth`)

## Result
