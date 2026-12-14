---
id: audio-spatial-3d-doppler
title: Doppler pitch shift on positional sounds
status: inprogress
priority: 28
complexity: 3
track: noita
depends: [audio-doppler-mix3d, audio-voice-rate-playback]
blocked-by: []
areas: [audio, host]
runner: claude
group: audio-spatial-3d-doppler
---

## Why

Spatial audio places a sound by pan and distance gain only
(`SpatialAudio.mix` in `AppleHost/SpatialAudio.swift`); a fast projectile
sounds the same approaching and receding. Two independent pieces make Doppler
possible: `audio-doppler-mix3d` computes a pitch multiplier per event and
carries it to the drain as `PendingItem.rate`, and `audio-voice-rate-playback`
lets the engine play one voice at a given rate. This goal joins them, so the
computed rate is the rate that is heard, and closes the published contract.

## Scope

- `AppleHost/AudioEngine.swift`: `drainPending()` passes `item.rate` to
  `schedule(...)` in `.real` mode, in place of the constant 1.0 left by
  `audio-voice-rate-playback`. `.skipped` mode keeps forwarding
  `(soundID, volume, pan)` to `router.sink`; `MixerTrace` gains `rate: Float`
  so a mixer test can see the value that reached the drain.
- `AppleHostTests/AudioEngineDopplerTests.swift` (created by
  `audio-doppler-mix3d`): end-to-end cases listed under Acceptance.
- `docs/interfaces/host-and-input.md`, spatial audio section: Doppler leaves
  the non-goals line; the section states `speedOfSound`, the clamp range, that
  the listener velocity is zero until `audio-listener-camera-smooth` feeds it,
  and that positionless events play at rate 1.0.

**Non-goals**: feeding listener velocity from the camera
(`audio-listener-camera-smooth`), Doppler in the deterministic renderer
(`audio-deterministic-doppler`), per-creature pitch variation
(`audio-creature-vocal-pitch-variation`), occlusion, `AVAudioEnvironmentNode`,
elevation or vertical panning, retuning `speedOfSound`.

Note for tuning: event velocities are `CellVelocity` with `Int8` components in
cells per tick, and `speedOfSound` is 60 cells per tick, so a source moving at
3 cells per tick shifts pitch by about 5 percent. The effect is subtle by
construction. Making it stronger means lowering `speedOfSound`, which is a
sound-design decision outside this goal.

## Acceptance

- `.skipped` mode: an explosion approaching the listener at 20 cells per tick
  produces a `MixerTrace` with `rate == 1.5` (within 0.001); the same event
  receding produces 0.75; `.ambientBed` and events played with no listener
  produce 1.0.
- A test with a recording stand-in for the resampler entry point, or an
  equivalent internal counter, shows that in the `.real` drain path the rate
  handed to `schedule(...)` equals `PendingItem.rate` for each item, and that
  items with rate 1.0 do not allocate a resampled buffer.
- All existing audio tests pass unmodified apart from `MixerTrace`
  initialisers that need the new field.
- `xcodebuild -project Noirpx.xcodeproj -scheme Noirpx -destination
  'platform=macOS,arch=arm64' test
  -only-testing:AppleHostTests/AudioEngineDopplerTests
  -only-testing:AppleHostTests/AudioEngineMixerTests
  -only-testing:AppleHostTests/SpatialAudioTests
  -only-testing:AppleHostTests/AudioEngineTests` passes, and
  `scripts/checks.sh <worktree> --full` passes.
- macOS app launch: sounds still play with correct pan and level; report the
  audible Doppler check as unverified if it cannot be judged by ear.
- No `Sources/SimulationCore` change; digest and rules versions unchanged.
- No showcase scenario: the change is audio only and scenario MP4s carry no
  sound. Say so in `## Result`.

## Result

The pitch each positional sound computes from its Doppler shift is now the
pitch that plays. In live playback the audio drain passes each sound's rate to
the voice: a sound at exactly normal pitch plays its decoded take unchanged,
and any other rate plays a resampled copy. In the silent test mode the drained
rate shows up in `MixerTrace.rate`. The deterministic renderer still renders
every sound at normal pitch (`audio-deterministic-doppler`). The spatial audio
section of `docs/interfaces/host-and-input.md` now describes Doppler. No
simulation code changed. New tests cover an explosion approaching at 20 cells
per tick (rate 1.5), receding (0.75), the ambient bed and no-listener cases
(1.0), and a live-playback check that only shifted sounds are resampled. The
one older test that expected unshifted playback was updated.

There is no showcase scenario: the change is audio only, and scenario videos
carry no sound.

Not verified: nobody has listened to the result, so the pitch shift and the pan
and loudness of sounds are unheard. The shift is mostly a few percent, so it is
subtle on purpose; the player's own casts carry the projectile's velocity and
may sound slightly off pitch. The app launched with sound and stayed up for 13
seconds, but no sound was triggered in that run, and logs and crash reports
were not read. The iOS build was not run by this pass. The cost of resampling
many shifted sounds at once was not measured, on Mac or iPhone.

Leftover, older than this goal: when a voice is stolen, the old buffer's
completion handler frees the slot the new sound is using. Slowed sounds play
longer, which widens that window.
