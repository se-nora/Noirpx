---
id: audio-listener-camera-smooth
title: Listener camera smoothing + velocity integration
status: planning
priority: 30
track: noita
depends: [audio-spatial-3d-doppler]
blocked-by: []
areas: [audio, host, camera]
group: audio-engine
---

## Why

Instant `listenerPosition` updates cause audible pops when the camera lerps. Doppler also needs listener velocity. This goal adds exponential smoothing to `AudioEngine.listenerPosition` and computes `listenerVelocity` from the smoothed position delta.

## Scope

- **AudioEngine** (`Sources/AppleHost/AudioEngine.swift`):
  - Add `smoothingHalfLife: TimeInterval = 0.1` (≈6 ticks at 60 Hz; configurable)
  - Internal `smoothedListenerPosition: CellPosition` (Float for lerp, snap to CellPosition on read)
  - Internal `lastSmoothedPosition: CellPosition` for velocity computation
  - On `listenerPosition` set (from `GameModel`): target = new position; each audio queue tick (or display link callback), `smoothedListenerPosition = lerp(smoothed, target, 1 - exp(-dt/halfLife))`
  - `listenerVelocity` = `(smoothedListenerPosition - lastSmoothedPosition) / dt` (cells/sec)
  - Both `smoothedListenerPosition` and `listenerVelocity` read under `listenerLock` in `play(_:)`
- **GameModel** (`Sources/AppleHost/GameModel.swift`):
  - Already updates `audioEngine.listenerPosition` from camera center
  - No change needed; smoothing happens inside `AudioEngine`
- **Tests** (`AppleHostTests/AudioEngineListenerSmoothingTests.swift`):
  - Step input: listenerPos (0,0) → (100,0); after 30 ticks (0.5 s), smoothed pos within 5% of target
  - Pan trajectory: event at fixed pos, listener moving → pan changes smoothly (no single-tick jump > 0.1)
  - Velocity: constant camera velocity → `listenerVelocity` matches within 10%
  - Deterministic: same camera path → same smoothed pos/vel sequence

Out of scope: Camera follow logic (already in `GameModel`), prediction/extrapolation, per-axis smoothing curves.

## Acceptance

- `AudioEngine.listenerPosition` setter accepts target; `smoothedListenerPosition` converges exponentially
- Pan test: listener moving past event → pan sweeps smoothly (max delta < 0.1/tick)
- Velocity test: constant velocity → `listenerVelocity` stable within 10%
- Doppler test: moving listener + stationary source → dopplerShift matches radial velocity
- All existing `SpatialAudioEngineTests` pass with smoothing enabled
- `swift test --parallel -c release` green

## Non-Goals

- Camera follow logic changes
- Prediction/extrapolation for networked play
- Per-axis half-life (single halfLife for both axes)

## Result