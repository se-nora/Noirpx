---
id: audio-spatial-3d-doppler
title: Spatial audio — 3D mix with Doppler shift
status: planning
priority: 28
complexity: 5
track: noita
depends: [audio-spatial, audio-event-velocity]
blocked-by: []
areas: [audio, host]
runner: claude
group: audio-engine
---

## Why

The `audio-spatial` goal (0.93.0) provides 2D pan + distance gain via `SpatialAudio.mix()`. Doppler pitch shift requires a 3D mix that also takes source and listener velocity, and the host engine must apply the resulting shift to `AVAudioPlayerNode.rate`. The `audio-event-velocity` goal (0.100.0) already added `CellVelocity` and `AudioEvent.velocity`, so both dependencies are merged and this goal is unblocked.

This is the smallest coherent slice of the audio foundation: pure `mix3D` math plus host wiring. Occlusion, listener smoothing, and camera-fed `listenerVelocity` are deferred to separate goals.

## Scope

- **`SpatialAudio`** (`Sources/AppleHost/SpatialAudio.swift` — kept in AppleHost, presentation-layer math; no SimulationCore changes):
  - New `struct Mix3D { let pan: Float; let gain: Float; let dopplerShift: Float }` — `dopplerShift` is a pitch multiplier (1.0 = no shift).
  - New constants: `speedOfSound: Float = 60.0` cells/tick (tunable game-design constant; 60 Hz tick), `minDopplerShift = 0.5`, `maxDopplerShift = 2.0` (±1 octave clamp).
  - New `static func mix3D(eventPos: CellPosition, eventVel: CellVelocity, listenerPos: CellPosition, listenerVel: CellVelocity) -> Mix3D`:
    - pan/gain delegate to existing `mix(eventPos:listenerPos:)` (single source of truth, no duplicated falloff math).
    - Doppler: `d = (eventPos - listenerPos)`; unit vector from source to listener `u`; `vs = dot(eventVel, u)` (source toward listener), `vl = -dot(listenerVel, u)` (listener toward source); `shift = (speedOfSound + vl) / (speedOfSound - vs)`, clamped to `[minDopplerShift, maxDopplerShift]`. Distance 0 → `u = .zero` → shift 1.0 naturally. Supersonic/negative denominator handled by the clamp, no special-casing.
  - Do not change `mix`, `Mix`, `panRadius`, `maxDistance`.
- **`AudioEngine`** (`Sources/AppleHost/AudioEngine.swift`):
  - Add `extension AudioEvent { var velocity: CellVelocity? }` mirroring the existing `position` extension (nil for `.ambientBed`).
  - Add thread-safe `listenerVelocity: CellVelocity` under the existing `listenerLock`; default `.zero`. Read position + velocity in one `listenerLock.withLock` round-trip in `play()` for a consistent snapshot.
  - `PendingItem` gains `let rate: Float`.
  - In `play(_:)`: positional events call `mix3D(...)` with event pos/vel + listener pos/vel → `pan`, `gain`, `rate = dopplerShift`. `.ambientBed` → rate 1.0 (positionless, no Doppler). No listener set → legacy fallback (`listenerPos = eventPos`, `listenerVel = .zero`) → rate 1.0, pan 0, gain 1 (unchanged legacy behavior).
  - `schedule(_:volume:pan:rate:buffer:)` sets `player.rate = rate` alongside `volume`/`pan`; `player.enableRate = true` once at player creation.
  - `.skipped` drain path keeps sink forwarding `(soundID, volume, pan)` — 3-tuple unchanged.
  - Test accessor `pendingItems` becomes `[(soundID, volume, pan, rate)]` (4th labeled element; source-compatible with existing labeled access).
- **Tests**:
  - `AppleHostTests/SpatialAudioTests.swift`: new `mix3D` unit tests — stationary → 1.0; source approaching 20 cells/tick → 1.5; receding → 0.75; clamp high (approach 40 → 2.0) and low (recede 100 → 0.5); perpendicular velocity → 1.0; zero distance → 1.0; negative coordinates; pan/gain parity with `mix`; determinism loop (1000 iters).
  - New `AppleHostTests/AudioEngineDopplerTests.swift`: `.skipped` mode + drain disabled; play positional events with velocities, assert `pendingItems` `rate` equals `SpatialAudio.mix3D(...)` for same inputs; ambientBed → 1.0; no listener → 1.0; clamp end-to-end.
- **Contract docs** (`docs/interfaces/host-and-input.md`): update the spatial-audio section — move Doppler out of non-goals, document `speedOfSound`, clamp, `listenerVelocity`, ambientBed rate 1.0.

Out of scope: SimulationCore changes (none — audio is presentation-only sidecar state excluded from the digest), occlusion, reverb, elevation/y-pan, `AVAudioEnvironmentNode`, listener smoothing (`audio-listener-camera-smooth`), camera feeding `listenerVelocity` (host wiring deferred), sample-accurate scheduling, multi-bus changes.

## Acceptance

- `SpatialAudio.mix3D` returns correct pan/gain/doppler for representative cases (unit tests: stationary, approach, recede, clamp both ends, perpendicular, zero distance, parity with `mix`, determinism).
- `AudioEngine.play(event)` with velocity captures `pendingItems` `rate = dopplerShift` (`.skipped` integration tests); clamp enforced end-to-end (approach 40 → rate 2.0).
- `.ambientBed` → rate 1.0; no listener → rate 1.0 (legacy preserved).
- All existing `SpatialAudioTests` + `SpatialAudioEngineTests` + `AudioEngineTests` pass unmodified.
- `swift test --parallel -c release` green; `xcodebuild` macOS Debug build green.
- No `Sources/SimulationCore` changes; digest/rules versions unchanged; old replays/saves unaffected.

## Open technical risk

The `player.rate` / `player.enableRate` mechanism in Scope is not expected to
work: `enableRate` belongs to `AVAudioPlayer`, not `AVAudioPlayerNode`, and the
node's `rate` is an `AVAudio3DMixing` property that takes effect only when it
feeds an `AVAudioEnvironmentNode`. The delivery architect must confirm a
mechanism that changes the rendered output (for example one
`AVAudioUnitVarispeed` per voice). `audio-creature-vocal-pitch-variation`
reuses it.

## Non-Goals

- Material-grid occlusion raycast
- Listener position/velocity smoothing (camera follow) — `audio-listener-camera-smooth`
- True 3D audio / HRTF / `AVAudioEnvironmentNode`
- Deterministic sample-accurate rendering
- Multi-bus mixer changes

## Rewrite before dispatch
The scope contradicts its own risk note. An implementation exists on `agent/audio-spatial-3d-doppler` (3888352e): start from it.
Fix this, then remove this section, before moving the goal to Todo.

## Result
