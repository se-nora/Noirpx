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
- Offline render, unchanged engine vs fixed engine: left-only music peak |R|
  0.25 to 0.0 (rms L 0.177 to 0.354); hard-left voice energy L=R=99.2 to L=198.5,
  R=0.0. Centered music and centered voice are unchanged (0.0000 dB). Before the
  fix 8 of the new tests failed, as intended (pan had no effect).
- Loudness: no gain compensation. A hard-panned voice is +3 dB on its side vs the
  same voice centered; a one-sided music file is +6 dB on its side vs the old mono
  mix. Deliberate change, not yet judged by ear.
- Tests: 5 new tests in `AppleHostTests/AudioEngineMixerTests.swift`, additions
  only. Hosted run 157 tests, 0 failures (AudioEngineMixerTests plus the 11 audio,
  music and deterministic regression classes). `scripts/checks.sh --quick` with the
  warning gate passed; no new warnings (only the baselined AppIntents tool line).
- PLAN.md "Music is mixed to mono; stereo is deferred" rewritten as a present-tense
  "Stereo output" bullet; `docs/interfaces/host-and-input.md` updated to match.
- No showcase scenario: audio only.
- Visual check recorded UNVERIFIED: the Release app launched muted-headless and the
  title and cave-run screens rendered normally, but the `AVAudioEngine start failed`
  log check was denied in unattended mode, so a live-engine start is not confirmed.

Unverified dimensions: stereo and pan on a real Mac, iPhone or headphones; live
engine start after the format change; the ambience bed stereo path (structural
only, no render test); the music cue path through `applyMusicCue`/`MusicStream`
(the left-only test plays a file through a fresh player on `musicMixer`); the
equal-power pan law is inferred from the measured ratio, not documented; the
hosted run covered 157 selected tests, the merge gate runs everything.
