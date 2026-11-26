---
id: audio-engine-spatial-occlusion
title: Audio engine — spatial occlusion and Doppler
status: planning
priority: 22
track: noita
depends: [audio-engine-foundation-core]
blocked-by: []
areas: [audio, sim-rules]
group: audio-engine
---

## Why

The core foundation (`audio-engine-foundation-core`) provides pan/distance and listener smoothing. For deeper immersion, sounds should be occluded by solid materials between event and listener (raycast through material grid), and fast-moving sources (projectiles, creatures) should exhibit Doppler pitch shift. This is a polish layer; the game is playable without it.

## Scope

- **Occlusion**: In `AudioEngine.play(_:)`, before computing pan/gain, raycast from `eventPos` to `listenerPos` through the material grid (read from latest `SimulationSnapshot`). Each solid cell (`material.isSolid`) attenuates gain by 0.5 (configurable). Raycast uses existing grid traversal (DDA/Bresenham). Result multiplies `SpatialAudio.mix` gain.
- **Doppler**: Use `AudioEvent.velocity` (added in core) to compute pitch multiplier: `pitch = 1.0 + (radialVelocity / speedOfSound)` where `speedOfSound = 340 cells/sec` (tuned). Apply to `AVAudioPlayerNode.rate` per voice.
- **HRTF stub**: Add `SpatialAudio.hrtfEnabled: Bool = false`; when true, route to future binaural processor (no-op for now).

Dependencies: needs `SimulationSnapshot` access in `AudioEngine` (read-only, via weak ref or injected callback). Simulation must expose a `materialAt(_:)` query for raycast.

## Acceptance

- Occlusion test: event at (0,0), listener at (10,0), solid rock at (5,0) → gain = 0.5 × free-space gain
- Doppler test: source moving toward listener at 100 cells/sec → pitch ≈ 1.29; moving away → pitch ≈ 0.77
- HRTF stub compiles, no runtime effect when disabled
- Deterministic: identical snapshot + event sequence → identical occlusion/Doppler results
- Performance: raycast + Doppler adds < 0.1 ms per event on M3 (Release)

## Non-Goals

- True HRTF/binaural rendering (stub only)
- Frequency-dependent occlusion (single gain multiplier is sufficient)
- Multi-path reflection/reverb

## Result