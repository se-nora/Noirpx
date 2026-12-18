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

## Result

Layer 1 of every biome's music now follows combat intensity instead of being
pinned to volume 0. `MusicIntensity` (new, `AppleHost/AudioMusicIntensity.swift`)
adds `SoundID.musicIntensityContribution` per drained combat sound
(`.explosionHigh` 0.5, `.explosionMedium` 0.3, `.creatureDeath` 0.3,
`.creatureHurt` 0.2, all else 0), rises in 30 steps, holds 180 steps, falls in
600 steps, and the shared step ticker applies it in `applyCrossfadeGains()`.
Reset on `.ambientStop` and engine restart. Intensity is only added while a
live music track has a layer 1 (documented; keeps the existing ducker tests
valid). Docs: `docs/interfaces/host-and-input.md`, `docs/music-bgm-plan.md`,
`PLAN.md`. `Tests/skip-list.tsv` gains one line for the `.real` test that skips
without an audio output device.

Checks: focused xcodebuild of five suites (84 tests, 0 failures);
`NOIRPX_WARNING_GATE=1 scripts/checks.sh --quick` exit 0, 0 warnings; Release
build and headless cave-run render fine. `--full` runs in `merge-goal.sh`.

No showcase scenario: the change is audio only and scenario MP4s carry no sound.

Unverified:
- Audibility of layer 1 in a fight and its fade-out by ear (nobody listened;
  headless runs the engine disabled, so the capture shows only that rendering is
  unaffected).
- Mix balance of base plus layer 1 at full intensity; zipper noise from the
  volume steps.
- Explosions duck the music bus, so layer onset lags up to about 1 s; not heard.
- Hard cuts of layer 1 on `.ambientStop` and engine restart; the `.real`
  `.ambientStop` reset has no dedicated test (shared helper and `.skipped` path
  are tested).
- No iPhone or iPad behaviour or performance.

Accepted risks: intensity is added regardless of the item's volume;
contributions stack to 1.0; the gate counts any live layered track, including a
fading-out biome. Rollback: revert the commit, or set `applyCrossfadeGains`
layer 1 back to 0.

Next planning: a by-ear check of layer 1, or an output-tap measurement goal;
later candidates are volume-scaled intensity, a short ramp on reset, and
aligning onset with the explosion duck.
