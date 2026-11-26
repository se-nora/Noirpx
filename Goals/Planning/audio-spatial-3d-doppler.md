---
id: audio-spatial-3d-doppler
title: Spatial audio — 3D mix with Doppler shift
status: planning
priority: 35
track: noita
depends: [audio-spatial, audio-event-velocity]
blocked-by: []
areas: [audio, host]
group: audio-engine
---

## Why

The `audio-spatial` goal (0.93.0) provides 2D pan + distance gain via `SpatialAudio.mix()`. Doppler pitch shift requires a 3D mix function that takes both source and listener velocity. This goal extends the spatial math and wires it into `AudioEngine`.

## Scope

- **CellVelocity** (new, `Sources/SimulationCore/Session/CellVelocity.swift`):
  - `struct CellVelocity: Equatable, Hashable, Sendable { let dx: Int8; let dy: Int8 }`
  - `static let zero = CellVelocity(dx: 0, dy: 0)`
  - Conversion to `SIMD2<Float>` for math
- **SpatialAudio** (`Sources/SimulationCore/Session/SpatialAudio.swift` — move to SimulationCore, or keep in AppleHost with dependency):
  - New `static func mix3D(eventPos: CellPosition, eventVel: CellVelocity, listenerPos: CellPosition, listenerVel: CellVelocity) -> Mix3D`
  - `struct Mix3D { let pan: Float; let gain: Float; let dopplerShift: Float }` — `dopplerShift` = pitch multiplier (1.0 = no shift)
  - Doppler formula: `dopplerShift = (speedOfSound + radialListenerVel) / (speedOfSound + radialSourceVel)` where `speedOfSound = 340.0` cells/sec (≈ 20 cells/tick at 60 Hz); radial = velocity projected onto event→listener vector
  - Clamp `dopplerShift` to `[0.5, 2.0]` (±1 octave, ~±12 semitones; Noita uses ~±2 semitones, so this is generous)
- **AudioEngine** (`Sources/AppleHost/AudioEngine.swift`):
  - Add `listenerVelocity: CellVelocity` (thread-safe via `listenerLock`)
  - In `play(_:)`: call `SpatialAudio.mix3D(...)` with event pos/vel + listener pos/vel
  - Apply `dopplerShift` to `AVAudioPlayerNode.rate` per voice (clamped to `[0.5, 2.0]`)
  - `.ambientBed`: no Doppler (positionless)
- **Tests** (`AppleHostTests/SpatialAudioTests.swift` + new `AudioEngineDopplerTests.swift`):
  - `SpatialAudio.mix3D` unit tests: stationary source/listener → dopplerShift = 1.0; source approaching at 20 cells/tick → shift ≈ 1.5; receding → ≈ 0.67
  - `AudioEngine` integration tests: play event with velocity, verify `player.rate` matches expected dopplerShift

Out of scope: Occlusion (next goal), listener smoothing (separate goal), deterministic scheduler.

## Acceptance

- `SpatialAudio.mix3D` returns correct pan/gain/doppler for representative cases (unit tests)
- `AudioEngine.play(event)` with velocity applies `player.rate = dopplerShift` (integration test)
- Doppler clamp prevents extreme shifts (test at 100 cells/tick → shift ≤ 2.0)
- All existing `SpatialAudioTests` + `SpatialAudioEngineTests` pass
- `swift test --parallel -c release` green; `xcodebuild` macOS Debug green

## Non-Goals

- Material-grid occlusion raycast
- Listener position/velocity smoothing (camera follow)
- Deterministic sample-accurate rendering
- Multi-bus mixer changes

## Result