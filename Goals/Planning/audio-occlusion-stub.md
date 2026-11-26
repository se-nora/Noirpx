---
id: audio-occlusion-stub
title: Audio occlusion — material-grid raycast interface
status: planning
priority: 28
track: noita
depends: [audio-spatial-3d-doppler]
blocked-by: []
areas: [audio, host, world]
group: audio-engine
---

## Why

Sounds should be attenuated by solid materials between the source and listener. This requires a raycast through the material grid. The full raycast implementation depends on simulation snapshot access; this goal defines the interface and a stub so the engine compiles and tests pass.

## Scope

- **AudioEngine** (`Sources/AppleHost/AudioEngine.swift`):
  - Add `weak var worldProvider: WorldProvider?` protocol for read-only material queries
  - Protocol `WorldProvider: Sendable { func materialAt(_ pos: CellPosition) -> Material? }`
  - `func occlusionGain(eventPos: CellPosition, listenerPos: CellPosition) -> Float`:
    - If `worldProvider == nil` → return 1.0 (stub)
    - Else: raycast (DDA) from eventPos to listenerPos; for each solid cell (`material.isSolid`), multiply gain by 0.5
    - Return clamped gain `[0.0, 1.0]`
  - In `play(_:)`: multiply `SpatialAudio.mix3D(...).gain` by `occlusionGain(...)`
- **GameModel** (`Sources/AppleHost/GameModel.swift`):
  - Implement `WorldProvider` using latest `SimulationSnapshot` (read-only chunk access)
  - Set `audioEngine.worldProvider = self` on init
- **Tests** (`AppleHostTests/AudioEngineOcclusionTests.swift`):
  - Stub test: no worldProvider → gain = 1.0
  - Mock worldProvider: solid at midpoint → gain = 0.5; two solids → 0.25
  - Deterministic: same world + positions → same gain

Out of scope: Optimized raycast (DDA vs Bresenham), frequency-dependent occlusion, non-solid material attenuation (water, lava), reverb/reflection.

## Acceptance

- `AudioEngine.occlusionGain` compiles and returns 1.0 when no worldProvider
- Mock worldProvider test: single solid cell on ray path → gain = 0.5 ± 0.001
- Integration test: `AudioEngine.play(event)` with mock world → captured gain includes occlusion
- Raycast handles negative coordinates, same-cell event/listener (gain = 1.0)
- Performance: 1000 raycasts < 1 ms on M3 (Release)
- All existing audio tests pass

## Non-Goals

- Full material-grid raycast with all materials (stub only; real implementation can be separate goal)
- Frequency-dependent attenuation
- Diffraction around corners
- Reverb/ambient occlusion

## Result