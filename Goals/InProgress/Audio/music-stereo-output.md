---
id: music-stereo-output
title: Stereo music output
status: inprogress
priority: 25
complexity: 5
track: noita
depends: []
blocked-by: []
areas: [audio, host]
group: audio
runner: claude
---

## Why

The music tracks are 48 kHz stereo, but every bus is 44.1 kHz mono:
`configureGraphIfNeeded` in `AppleHost/AudioEngine.swift` connects the bus
mixers and `masterMixer` with the mono `bufferFormat`, so music loses its
stereo width. Per-voice SFX `pan` very likely has no effect on a mono bus
either; confirm that first, because the fix is the same stereo master path.

## Scope

The audio graph from the music mixer through `masterMixer` to the main mixer,
and the SFX path as far as panning needs it. The `.deterministic` mono mix is
out of scope.

## Acceptance

- `musicMixer`, `masterMixer` and the connection to the main mixer carry two
  channels.
- In an offline render, a left-only test file produces a non-zero left channel
  and a silent right channel.
- In an offline render, a full-left panned SFX voice has less energy on the
  right than on the left, or the goal records that SFX stay mono and why.
- The `.deterministic` mono mix and its tests are unchanged.
- All music and mixer tests pass unmodified, with zero warnings.
- The sentence in PLAN.md that defers stereo is rewritten.
- No showcase scenario: audio only. Say so in `## Result`.

## Result

Stereo buses and audible SFX pan, verified by offline render (not by ear).

- `AppleHost/AudioEngine.swift`: new `busOutputFormat` (44.1 kHz stereo); the four
  bus mixers, `masterMixer` and the `masterMixer` to main mixer connection use it.
  Voices still enter their bus mono, so `pan` now acts at the mixer input.
  `bufferFormat`, the `.deterministic` mono mix and its golden hashes are unchanged
  by design.
- Rebase: the branch was rebased onto main after music-stinger-playback landed.
  Conflicts in `AppleHost/AudioEngine.swift`, `PLAN.md` and
  `docs/interfaces/host-and-input.md` were resolved keeping both sides. The stinger
  player connects to `masterMixer` at its file's processing format, so it works with
  the stereo master (the 14 AudioEngineStingerTests pass; there is no
  stereo-specific stinger render test).
- Before/after evidence (earlier pass, offline render): 8 new tests failed on the
  old mono graph; left-only music peak |R| 0.25 to 0.0; hard-left voice energy
  L=R=99.2 to L=198.5, R=0.0; centred music and voice unchanged (0.0000 dB).
- Loudness: no gain compensation. A hard-panned voice is +3 dB on its side vs the
  same voice centered; a one-sided music file is +6 dB on its side vs the old mono
  mix. Deliberate change, not yet judged by ear.
- Tests: 5 new tests in `AppleHostTests/AudioEngineMixerTests.swift`, additions
  only. Hosted Release run on the rebased branch: 227 tests, 0 failures, across 16
  audio classes (AudioEngineMixerTests 25 incl. the 5 new, AudioEngineStingerTests
  14, AudioEngineTests 16, AudioEngineMusicLayersTests 31, AudioEngineDopplerTests
  19, MusicStreamTests 4, the deterministic classes 12/11/10,
  AudioDeterministicGoldenTests 8, SpatialAudioEngineTests 8,
  AudioEngineRegressionTests 3, GameModelMusicTests 12, AudioBusDuckerTests 21,
  AudioEngineOcclusionTests 15, AudioEngineListenerSmoothingTests 18).
- `NOIRPX_WARNING_GATE=1 scripts/checks.sh <worktree> --quick` on the rebased
  branch: exit 0, 4174 xctest passed, 65 swift-testing passed, warning gate PASS
  (only baselined warnings). Eleven runtime priority-inversion lines in
  AudioEngineStingerTests belong to the stinger goal's code.
- PLAN.md "Music is mixed to mono; stereo is deferred" rewritten as a present-tense
  "Stereo output" bullet; `docs/interfaces/host-and-input.md` updated to match.
- No showcase scenario: audio only.
- Visual check recorded PASS with 2 captures (title screen and cave run render
  normally; Release app, headless, muted). Live audio-engine start and audible
  stereo cannot be observed muted headless.
- Reviewer: APPROVE. QA: ACCEPT WITH LIMITS.

Unverified dimensions: stereo and pan heard on a real Mac output, iPhone or
headphones; live engine start after the format change; the ambience bed stereo path
(structural only, no render test); the `applyMusicCue`/`MusicStream` cue path (the
test plays a fresh player on `musicMixer`); a stereo stinger render through the
master; the equal-power pan law is inferred from a measured ratio, not documented;
loudness (+3 dB for a hard-panned voice, +6 dB for a one-sided music file, no gain
compensation) not judged by ear.
