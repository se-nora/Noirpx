---
id: audio-bus-ducking
title: Loud SFX duck the music, ambient and voice buses
status: inprogress
priority: 30
complexity: 5
track: noita
depends: [audio-bus-model]
blocked-by: []
areas: [audio, host]
group: audio
runner: claude
---

## Why

Explosions are the loudest sounds in a run and they play on top of looping
biome music at full level, so the blast and the music mask each other. The
engine has four bus mixers (`sfxMixer`, `ambientMixer`, `musicMixer`,
`voiceMixer` in `AppleHost/AudioEngine.swift`) and every `MixerTrace` carries a
`duckGain` field, but nothing computes a duck gain: the field is the constant
`1.0` (`AudioEngine.swift:962`) and the bus mixers stay at unity. A stepped,
pure ducker gives a reproducible gain curve that tests can assert without audio
hardware.

## Scope

**`AppleHost/AudioBusDucker.swift`** (new, Foundation only, no AVFoundation):

- `struct BusDucker: Sendable` holding one current gain per ducked bus
  (`AudioRouter.Bus.music`, `.ambient`, `.voice`). `.sfx` is never ducked and
  always reports 1.0.
- `mutating func noteTrigger()` marks a ducking trigger at the current step.
- `mutating func step()` advances one step of 1/60 s. While a trigger is at
  most `idleSteps` (30) old, each bus moves toward its duck target; afterwards
  it moves back toward 1.0.
- `func gain(for bus: AudioRouter.Bus) -> Float` and `var isAtRest: Bool` (all
  gains 1.0 and no trigger within `idleSteps`).
- Constants, per bus: duck target music 0.2, ambient 0.5, voice 0.7; attack
  steps music 3, ambient 6, voice 12; release steps music 60, ambient 120,
  voice 30. The curve is linear per step (target reached exactly after the
  attack or release step count), so it needs no transcendental functions.
  Gains stay in `[0, 1]`.

**`AppleHost/AudioRouter.swift`**:

- `SoundID.triggersDucking: Bool`, an exhaustive `switch` (no `default`), true
  for `.explosionMedium` and `.explosionHigh`, false for every other case.
  Material contacts, spells and creature vocals do not duck: contacts repeat
  continuously in a busy cave and would hold the music down for the whole run.

**`AppleHost/AudioEngine.swift`**:

- One `BusDucker` owned by `audioQueue`.
- `drainPending()` calls `noteTrigger()` for each item it schedules (after
  cooldown and voice allocation) whose `SoundID.triggersDucking` is true, and
  writes `ducker.gain(for: bus)` of the item's own bus into
  `MixerTrace.duckGain` in place of the constant.
- The ducker advances on a step ticker, not in `drainPending()`: drains happen
  only when events arrive, so a release has to progress while the queue is
  empty. Generalise the existing crossfade ticker (`scheduleCrossfadeTick`,
  `audioQueue.asyncAfter` every `crossfadeTickInterval`, real mode only) into
  one step ticker that runs while either the crossfade is in progress or the
  ducker is not at rest, and stops otherwise. No second timer.
- After every step, and after a trigger, apply the gains to
  `musicMixer.outputVolume`, `ambientMixer.outputVolume` and
  `voiceMixer.outputVolume`. `sfxMixer` and `masterMixer` are untouched. Bus
  and master volume settings keep flowing through `router.effectiveVolume` and
  the music player volumes; the mixer output volumes carry only the duck gain.
- `func advanceBusDuckerForTesting(steps: Int)` steps the ducker synchronously
  on `audioQueue`, mirroring `advanceCrossfadeForTesting()`, and an internal
  accessor returns the current duck gain per bus.

**Tests**:

- New `AppleHostTests/AudioBusDuckerTests.swift` for the pure struct.
- Additions to `AppleHostTests/AudioEngineMixerTests.swift` for the engine
  wiring in `.skipped` mode. The existing expectation at
  `AudioEngineMixerTests.swift:221` (`duckGain == 1.0` for a batch that
  contains `.explosionHigh`) is rewritten to the new contract: the trace of an
  `.sfx` item reports 1.0; a music-bus item drained after a trigger and N
  steps reports the ducked gain.

**Docs**: the audio part of `docs/interfaces/host-and-input.md` gains a short
present-tense paragraph on ducking (trigger set, targets, step counts).

**Non-goals**: per-event duck depth, side-chain analysis of rendered audio,
ducking driven by wall-clock time, new buses, adaptive music layers
(`audio-music-layer-intensity`), bit-identical buffer rendering
(`audio-deterministic-core`).

Assumption: only medium and high explosions trigger ducking. Widening the set
is a one-line change in `SoundID.triggersDucking`.

## Acceptance

- Pure ducker: after `noteTrigger()`, music gain is 0.2 after 3 steps, ambient
  0.5 after 6, voice 0.7 after 12 (each within 0.001), and none goes below its
  target.
- Pure ducker: gains hold at target while triggers keep arriving within 30
  steps; with no further trigger, release starts at step 31 and music is back
  at 1.0 after 60 more steps, ambient after 120, voice after 30.
- Pure ducker: a trigger during release turns the curve back toward the target
  from the current gain, with no jump larger than one attack step.
- Two runs of the same trigger and step sequence give identical gain sequences
  (`==` on `[Float]`); `.sfx` gain is 1.0 at every step.
- Engine, `.skipped` mode: playing `.explosionHigh`, draining, then
  `advanceBusDuckerForTesting(steps: 3)` leaves the music duck gain at 0.2 and
  the next drained music-bus `MixerTrace.duckGain` at 0.2; a batch with only
  `.materialContact` and `.spellCast` leaves all gains at 1.0.
- Engine: after a trigger and 200 steps without events the ducker is at rest
  and all three mixer output volumes are 1.0.
- A test named for intent pins the tradeoff: `testMaterialContactDoesNotDuck`.
- `xcodebuild -project Noirpx.xcodeproj -scheme Noirpx -destination
  'platform=macOS,arch=arm64' test -only-testing:AppleHostTests/AudioBusDuckerTests
  -only-testing:AppleHostTests/AudioEngineMixerTests
  -only-testing:AppleHostTests/AudioEngineMusicLayersTests
  -only-testing:AppleHostTests/AudioEngineTests` passes, and
  `scripts/checks.sh <worktree> --full` passes.
- macOS app launch: an explosion audibly dips the music and it recovers within
  about a second; report it as unverified if no output device is available.
- No showcase scenario: the change is audio only and scenario MP4s carry no
  sound. Say so in `## Result`.

## Result

A pure stepped `BusDucker` (`AppleHost/AudioBusDucker.swift`) now ducks the
music, ambient and voice buses under `.explosionMedium` and `.explosionHigh`
(`SoundID.triggersDucking`, an exhaustive switch). `AudioEngine` replaces the
constant `MixerTrace.duckGain = 1.0` with the ducker's gain, writes it to the
three bus mixers' `outputVolume`, and runs the crossfade and the ducker from one
shared 1/60 s step ticker (the crossfade-only ticker is gone). The sfx and
master mixers are never ducked.

Evidence: 77 focused xcodebuild tests with 0 failures (AudioBusDuckerTests 15,
AudioEngineMixerTests 17, AudioEngineMusicLayersTests 22, AudioEngineTests 15,
AudioEngineDopplerTests 8), including a `.real`-mode test that observes the
mixer volume dip and release on the real ticker; `scripts/checks.sh --quick`
exit 0 (xctest 3527 passed, warning gate 0 warnings). Code review: APPROVE.
Visual check: PASS (Release build, muted headless title screen). The delivery
gate runs `--full`.

No showcase scenario: the change is audio only and scenario MP4s carry no
sound.

Decisions:
- Depth is an integer per bus, not a Float ramp with snapping. A snap rule
  breaks the per-step attack bound when a retrigger lands mid-release; integer
  depth keeps it by construction and makes the return to exactly 1.0 exact.
- "60 more steps" is read as 60 release moves counted from step 30: music is
  back at 1.0 at step 90, ambient at 150, voice at 60.
- `.skipped` mode notes a trigger even when `pickTake` returns nil, while
  `.real` drops it; the cooldown-demoted and nil-allocation cases do not duck.
- The `.ambientBed` trace reports the music-bus duck gain while the bed is
  attenuated by the ambient gain (documented in the interface doc).

Unverified:
- The audible dip and recovery on a macOS launch: agents cannot hear. Only the
  `.real` test observed the mixer volume dipping and releasing.
- Zipper noise or a click from the 3-step (about 50 ms) music attack.
- The voice and ambient ducks are inaudible today because nothing routes to
  `.voice` or `.ambient`.
- The `.real` test needs an audio output device and skips without one
  (`Tests/skip-list.tsv`).
