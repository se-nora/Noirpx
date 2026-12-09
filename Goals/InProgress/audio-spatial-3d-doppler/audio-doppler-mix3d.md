---
id: audio-doppler-mix3d
title: Doppler shift math and per-event rate in the audio engine
status: inprogress
priority: 1
complexity: 3
track: noita
depends: [audio-spatial, audio-event-velocity]
blocked-by: []
areas: [audio, host]
group: audio-spatial-3d-doppler
runner: claude
---

## Why

`AudioEvent` payloads carry a `CellVelocity` for explosions, spell casts and
creature sounds, but the host ignores it: `SpatialAudio.mix` takes positions
only. Doppler needs a pure function from source and listener position and
velocity to a pitch multiplier, and the engine has to carry that multiplier
with each queued event. This goal delivers both without touching playback, so
every result is checkable in `.skipped` mode. `audio-listener-camera-smooth`
and `audio-deterministic-doppler` consume the same values.

## Scope

**`AppleHost/SpatialAudio.swift`**:

- `struct Mix3D: Equatable, Sendable { let pan: Float; let gain: Float;
  let dopplerShift: Float }`; `dopplerShift` is a pitch multiplier, 1.0 means
  no shift.
- Constants `speedOfSound: Float = 60.0` (cells per tick),
  `minDopplerShift: Float = 0.5`, `maxDopplerShift: Float = 2.0`.
- `static func mix3D(eventPos: CellPosition, eventVel: CellVelocity,
  listenerPos: CellPosition, listenerVel: CellVelocity) -> Mix3D`:
  - `pan` and `gain` come from the existing `mix(eventPos:listenerPos:)`; the
    falloff math is not duplicated;
  - with `u` the unit vector from source to listener, `vs = dot(eventVel, u)`
    (source speed toward the listener) and `vl = -dot(listenerVel, u)`
    (listener speed toward the source),
    `shift = (speedOfSound + vl) / (speedOfSound - vs)`, clamped to
    `[minDopplerShift, maxDopplerShift]`;
  - zero distance gives 1.0; a denominator at or below zero (source at or
    above the speed of sound toward the listener) gives `maxDopplerShift`;
    the result is always finite.
- `mix`, `Mix`, `panRadius` and `maxDistance` are unchanged.

**`AppleHost/AudioEngine.swift`**:

- `extension AudioEvent { var velocity: CellVelocity? }` beside the existing
  `position` and `tick` extensions, as an exhaustive `switch`: the payload
  velocity for `.explosion`, `.spellCast`, `.creatureHurt`, `.creatureDeath`;
  `nil` for `.materialContact`, `.ambientBed`, `.ambientStop`.
- `var listenerVelocity: CellVelocity`, default zero, stored under
  `listenerLock`. `play(_:)` reads listener position and velocity in one
  `listenerLock.withLock` (the position read at `AudioEngine.swift:671` uses
  the backing field without the lock today).
- `PendingItem` gains `let rate: Float`. `play(_:)` sets it from
  `mix3D(...).dopplerShift` for a positional event with a listener set (a
  `nil` event velocity counts as zero); 1.0 for positionless events and when
  no listener is set.
- The test accessor `pendingItems` gains a fourth labelled element `rate`.
- Playback is unchanged: `schedule(...)` and the drain do not read `rate` in
  this goal.

**Tests**: additions to `AppleHostTests/SpatialAudioTests.swift` and new
`AppleHostTests/AudioEngineDopplerTests.swift`.

**Reference material**: branch `agent/audio-spatial-3d-doppler` (commit
3888352e, worktree `/Users/nora/Noirpx-worktrees/audio-spatial-3d-doppler`)
implements this slice against a much older `main`. Port `mix3D`, the
`velocity` extension, `listenerVelocity`, `PendingItem.rate` and both test
files from `git show 3888352e`, adapting to the current `AudioEvent` cases
(creature events carry `kind`; `.materialContact` and `.ambientStop` exist)
and to the voice pool. Do not port its `player.rate` and `player.enableRate`
lines: `enableRate` is not a member of `AVAudioPlayerNode`, and the node's
`rate` does not change rendered pitch in this graph. Do not merge or rebase
that branch.

**Non-goals**: any audible change (`audio-voice-rate-playback` and the parent
`audio-spatial-3d-doppler`), feeding `listenerVelocity` from the camera
(`audio-listener-camera-smooth`), doc contract changes (parent goal),
`Sources/SimulationCore` changes.

## Acceptance

- `mix3D` unit tests: stationary source and listener give 1.0; source
  approaching at 20 cells per tick gives 1.5; receding at 20 gives 0.75;
  approaching at 40 clamps to 2.0; receding at 100 clamps to 0.5; approaching
  at 60 and at 100 (denominator zero and negative) both give 2.0; velocity
  perpendicular to the
  line of sight gives 1.0; zero distance gives 1.0; a listener moving toward a
  stationary source at 30 gives 1.5; negative coordinates give the same
  result as the mirrored positive case.
- `mix3D(...).pan` and `.gain` equal `mix(...)` for the same positions over a
  table of at least 20 position pairs.
- 1000 repeated calls with identical inputs return identical values.
- Engine, `.skipped` mode with drain disabled: `pendingItems` `rate` equals
  `SpatialAudio.mix3D(...).dopplerShift` for an explosion, a spell cast and a
  creature sound with velocities; `.materialContact` with a listener set gives
  1.0; `.ambientBed` gives 1.0; any event with no listener set gives 1.0;
  setting `listenerVelocity` changes the rate as `mix3D` predicts.
- All existing audio tests pass, changed only where they destructure
  `pendingItems` positionally.
- `xcodebuild -project Noirpx.xcodeproj -scheme Noirpx -destination
  'platform=macOS,arch=arm64' test
  -only-testing:AppleHostTests/SpatialAudioTests
  -only-testing:AppleHostTests/AudioEngineDopplerTests
  -only-testing:AppleHostTests/SpatialAudioEngineTests
  -only-testing:AppleHostTests/AudioEngineTests` passes, and
  `scripts/checks.sh <worktree> --full` passes.
- No showcase scenario: nothing visible or audible changes. Say so in
  `## Result`.

## Result

All acceptance criteria met:

- **`AppleHost/SpatialAudio.swift`**: Added `Mix3D` struct with `pan`, `gain`, `dopplerShift`; constants `speedOfSound=60.0`, `minDopplerShift=0.5`, `maxDopplerShift=2.0`; `mix3D(eventPos:eventVel:listenerPos:listenerVel:)` function computing Doppler shift from source and listener velocities along the line of sight, clamping to `[0.5, 2.0]`, handling zero distance and denominator edge cases. Fixed unit vector direction bug (from source→listener, not listener→source).

- **`AppleHost/AudioEngine.swift`**: Added exhaustive `AudioEvent.velocity` extension (returns payload velocity for `.explosion`, `.spellCast`, `.creatureHurt`, `.creatureDeath`; `nil` for `.materialContact`, `.ambientBed`, `.ambientStop`); added `listenerVelocity` property protected by `listenerLock`; `PendingItem` gains `rate: Float`; `play(_:)` reads listener position and velocity under the lock and computes `rate` from `mix3D().dopplerShift` (1.0 for positionless events or no listener); updated `pendingItems` test accessor to return 4-tuple with `rate`.

- **Tests**: `SpatialAudioTests.swift` — 12 new `mix3D` tests covering all acceptance cases (stationary, approaching/receding at various speeds, clamping, perpendicular, zero distance, listener motion, negative coordinates, pan/gain parity with `mix`, determinism 1000 iterations). All 23 SpatialAudio tests pass. `AudioEngineDopplerTests.swift` — 7 new `.skipped` mode tests covering engine integration: explosion/spell/creature events with velocities yield `rate == dopplerShift`; `.materialContact` with listener gives 1.0; `.ambientBed` gives 1.0; no listener gives 1.0; setting `listenerVelocity` changes rate per `mix3D`. All 7 tests pass.

- **Full AppleHostTests suite**: 380 tests pass (0 failures).

- **No showcase scenario**: This goal adds only internal math and engine plumbing — no audible or visible change to the game.
