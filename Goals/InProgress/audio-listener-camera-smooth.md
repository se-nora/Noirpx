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

`AudioEngine.updateListener(target:tick:)` smooths the audio listener with a per-tick exponential filter (half-life 6 ticks, clamped 1...600, alpha from `exp2f`, steps capped at 32 half-lives) and derives `listenerVelocity` from the last tick's smoothed displacement (rounded and clamped to Int8), so listener-side Doppler is now live. `GameModel.update(at:)` feeds it the body center and `bundle.tick` each run frame, and reseeds on a `runGeneration` change. The `listenerPosition` setter stays an immediate hard set that clears the filter; setting nil also zeroes the velocity. Docs (`docs/interfaces/host-and-input.md`) and a PLAN.md note describe the behavior and its tradeoff.

Corrections to the criteria above (PO brief): smoothing is tick-driven, not wall-clock or 1/60; the 1% at 30 ticks threshold is mathematically unreachable at half-life 6, so the tests use 5% at 30 and 1% at 45 ticks; velocity is the last tick's displacement (not an average) so that one call over n ticks is bitwise equal to n single-tick calls.

Evidence: 18 `AudioEngineListenerSmoothingTests` and 3 `GameModelListenerWiringTests` (the `runGeneration` reseed test fails without its branch) plus the existing audio suites pass in the hosted `AppleHostTests` step (181 audio tests, 0 failures); `NOIRPX_WARNING_GATE=1 scripts/checks.sh --quick` green; both new test files registered in the pbxproj. A muted headless smoke of a Release build (title and cave run) shows the screens unchanged; it is not audio evidence.

No showcase scenario: the change is audio only, and scenario MP4s carry no audio, so nothing visible changes.

Unverified dimensions:
- Nobody has heard it: whether the pops are gone and the glide is unobtrusive (needs `--sound`).
- Own-event lag: while moving, the player's own sounds are mixed against the trailing listener (about 8.2 cells per cell/tick of speed): pan about 0.33 toward the direction of travel and gain 0.87 walking, gain about 0.6 falling, 1.7 to 5 % sharp, occlusion traced from the trail. Pinned by `testOwnEventTrailsBodyCenterWhileWalking`, documented, not heard. Follow-up `audio-listener-own-event-lag` (Goals/Planning) mixes events near the raw target from the raw target. Other follow-ups not filed: a teleport or large-jump snap threshold, an optional velocity clamp.
- Listener Doppler on a device; the iPhone.
- `swift test --parallel -c release` runs in the delivery script, not before it.
- The full hosted suite was not repeated after the final test-only commit; only the wiring suite was.