---
id: audio-music-layer-intensity
title: Second music layer follows combat intensity
status: inprogress
priority: 20
complexity: 5
track: noita
depends: [audio-bus-ducking]
blocked-by: []
areas: [audio, host]
runner: claude
---

## Why

Every biome ships two looping music stems, `music-<biome>-base` and
`music-<biome>-layer1`, and the engine loads and schedules both in sync
(`scheduleBiomePlayers` in `AppleHost/AudioEngine.swift`). Only the base stem
is ever heard: `applyCrossfadeGains()` sets the layer 1 player volume to 0.0
on every pass (`AudioEngine.swift:1317`). Half of the music content is
inaudible, and the music never reacts to what happens in the run. Per-biome
beds, looping and the 2 second equal-power crossfade between biomes already
work; the missing piece is a value that drives the second layer.

## Scope

**`AppleHost/AudioMusicIntensity.swift`** (new, Foundation only):

- `struct MusicIntensity: Sendable` with `mutating func add(_ amount: Float)`,
  `mutating func step()` (one step of 1/60 s), `var gain: Float` (0 to 1) and
  `var isAtRest: Bool` (gain and target both 0).
- `add` raises a target, clamped to 1. `step` moves `gain` toward the target
  by at most 1/30 per step (full rise in 0.5 s). After `holdSteps` (180, 3 s)
  without an `add`, the target falls by 1/600 per step (full fall in 10 s).
  Linear arithmetic only; same call sequence gives the same gain sequence.

**`AppleHost/AudioRouter.swift`**:

- `SoundID.musicIntensityContribution: Float`, an exhaustive `switch` (no
  `default`): `.explosionHigh` 0.5, `.explosionMedium` 0.3, `.creatureDeath`
  0.3, `.creatureHurt` 0.2, every other case 0.

**`AppleHost/AudioEngine.swift`**:

- One `MusicIntensity` owned by `audioQueue`. `drainPending()` calls `add`
  for each item it schedules with a non-zero contribution.
- The step ticker that `audio-bus-ducking` shares between the crossfade and
  the ducker also steps the intensity, and keeps running while the intensity
  is not at rest.
- `applyCrossfadeGains()` sets the layer 1 player volume of each biome to
  `lastKnownMusicVolume * crossfadeGain(for: slug) * intensity.gain` in place
  of the constant 0.0. The base layer volume rule is unchanged, so the layer
  follows the same biome crossfade as its base.
- Entering the sanctuary (`.ambientStop`) and engine restarts reset the
  intensity to 0.
- `func advanceMusicIntensityForTesting(steps: Int)` and an internal accessor
  for the current gain, mirroring `advanceCrossfadeForTesting()`.

**Tests**: new `AppleHostTests/AudioMusicIntensityTests.swift` for the pure
struct; additions to `AppleHostTests/AudioEngineMusicLayersTests.swift` for
the engine wiring.

**Docs**: the audio part of `docs/interfaces/host-and-input.md` gains a short
present-tense paragraph on the two music layers and what drives the second.

**Non-goals**: new music or ambience assets, a separate non-musical ambience
loop on the ambient bus, changes to the biome crossfade length, depth-driven
or health-driven intensity, new `AudioEvent` cases or any
`Sources/SimulationCore` change, a biome registry lookup (the engine's
existing biome name mapping stays).

Assumption: intensity comes from combat sounds the engine already receives
(explosions, creature hurt and death). Changing the driver later means
editing the `musicIntensityContribution` table or calling `add` from another
source; the layer mixing does not change.

## Acceptance

- Pure struct: from rest, `add(0.5)` then 15 steps gives gain 0.5; it holds
  0.5 through step 180 after the add; it is back at 0 no later than 300 steps
  after the hold ends; `add` beyond 1 clamps; two identical call sequences
  give identical gain sequences.
- Engine, `.skipped` mode: with biome music scheduled and no combat events,
  the layer 1 volume is 0.0 and the existing
  `AudioEngineMusicLayersTests` pass unmodified.
- Engine: after draining `.explosionHigh` and
  `advanceMusicIntensityForTesting(steps: 15)`, the layer 1 volume of the
  current biome equals `musicVolume * 0.5` (within 0.001) and the base volume
  is unchanged.
- Engine: during a biome crossfade with intensity 1.0, each biome's layer 1
  volume equals its base volume at every step.
- Engine: `.materialContact` and `.spellCast` leave the intensity at 0 (test
  named `testMaterialContactDoesNotRaiseMusicIntensity`).
- Engine: `.ambientStop` resets the intensity to 0.
- `xcodebuild -project Noirpx.xcodeproj -scheme Noirpx -destination
  'platform=macOS,arch=arm64' test
  -only-testing:AppleHostTests/AudioMusicIntensityTests
  -only-testing:AppleHostTests/AudioEngineMusicLayersTests
  -only-testing:AppleHostTests/AudioEngineMixerTests
  -only-testing:AppleHostTests/AudioEngineTests` passes, and
  `scripts/checks.sh <worktree> --full` passes.
- macOS app launch: the second layer is audible during a fight and fades out
  afterwards; report it as unverified if no output device is available.
- No showcase scenario: the change is audio only and scenario MP4s carry no
  sound. Say so in `## Result`.
