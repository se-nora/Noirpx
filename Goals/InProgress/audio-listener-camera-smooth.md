---
id: audio-listener-camera-smooth
title: Listener camera smoothing + velocity integration
status: inprogress
priority: 30
complexity: 5
track: noita
depends: [audio-spatial-3d-doppler]
blocked-by: []
areas: [audio, host, camera]
runner: claude
group: audio-engine
---

## Why

Instant `listenerPosition` updates cause audible pops when the camera lerps. Doppler (added by `audio-spatial-3d-doppler`) needs `listenerVelocity`. This goal adds exponential smoothing to `AudioEngine.listenerPosition` and computes `listenerVelocity` (cells/tick) from the smoothed position delta per tick.

## Scope

- **AudioEngine** (`AppleHost/AudioEngine.swift`):
  - Add `smoothingHalfLife: TimeInterval = 0.1` (≈6 ticks at 60 Hz; configurable constant)
  - Internal `smoothedListenerPosition: CellPosition?` (Float for lerp, snap to CellPosition on read)
  - Internal `lastSmoothedPosition: CellPosition?` for velocity computation
  - On `listenerPosition` set (from `GameModel`): target = new position; each tick in `play()`, `smoothedListenerPosition = lerp(smoothed, target, 1 - exp(-dt/halfLife))` where `dt = 1/60` (fixed tick)
  - `listenerVelocity: CellVelocity` = `(smoothedListenerPosition - lastSmoothedPosition) * tickRate` (cells/tick), under `listenerLock`
  - Both `smoothedListenerPosition` and `listenerVelocity` read under `listenerLock` in `play()`
  - `listenerPosition = nil` resets smoothing state; next non-nil seeds without velocity spike
- **GameModel** (`AppleHost/GameModel.swift`):
  - Already updates `audioEngine.listenerPosition` from camera center
  - No change needed; smoothing happens inside `AudioEngine`
- **Tests** (`AppleHostTests/AudioEngineListenerSmoothingTests.swift`):
  - Step input: listenerPos (0,0) → (100,0); after 30 ticks (0.5 s), smoothed pos within 1% of target
  - Pan trajectory: event at fixed pos, listener moving → pan changes smoothly (no single-tick jump > 0.1)
  - Velocity: constant camera velocity → `listenerVelocity` matches within 5%
  - Deterministic: same camera path → same smoothed pos/vel sequence (bitwise identical)
  - `listenerPosition = nil` reset behavior
  - Half-life clamping (≥ 1 tick, ≤ 10 s)

Out of scope: Camera follow logic (already in `GameModel`), prediction/extrapolation, per-axis smoothing curves, Doppler math (in `audio-spatial-3d-doppler`).

## Acceptance

- `AudioEngine.listenerPosition` setter accepts target; `smoothedListenerPosition` converges exponentially
- Pan test: listener moving past event → pan sweeps smoothly (max delta < 0.1/tick)
- Velocity test: constant velocity → `listenerVelocity` stable within 5% (cells/tick)
- Doppler test: moving listener + stationary source → `dopplerShift` matches radial velocity via `SpatialAudio.mix3D`
- All existing `SpatialAudioEngineTests` + `AudioEngineTests` pass with smoothing enabled
- `xcodebuild test -scheme Noirpx -destination 'platform=macOS'` green
- `swift test --parallel -c release` green

## Non-Goals

- Camera follow logic changes
- Prediction/extrapolation for networked play
- Per-axis half-life (single halfLife for both axes)
- Doppler pitch shift calculation (handled by `audio-spatial-3d-doppler`)

## Result