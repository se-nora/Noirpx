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
