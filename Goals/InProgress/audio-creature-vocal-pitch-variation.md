---
id: audio-creature-vocal-pitch-variation
title: Deterministic pitch variation for creature vocals
status: inprogress
priority: 32
complexity: 3
track: noita
depends: [audio-sfx-pcm-encoding-fix, audio-assets-creature-vocals, audio-spatial-3d-doppler]
blocked-by: []
areas: [audio]
group: audio-engine
---

## Why

PLAN.md pillar 6 (feel): repeated hits on one creature play an identical sample.
A small pitch change per event removes the machine-gun effect without more
assets.

## Scope

- A pure function in `AppleHost` mapping `(creatureId, tick, hurt or death)` to a
  playback rate within ±1 semitone, hashed with `SplitMix64`. No
  `Float.random`, no wall clock, no SimulationCore change.
- Apply it to creature vocal events only, multiplied with the Doppler rate from
  `audio-spatial-3d-doppler` through that goal's per-voice rate mechanism.
- Check first that the mechanism changes playback: `AVAudioPlayerNode.rate` is
  an `AVAudio3DMixing` property and is expected to have no effect while voices
  feed `AVAudioMixerNode` buses. If Doppler did not deliver a working
  mechanism, this goal adds one (for example `AVAudioUnitVarispeed` per voice).

Out of scope: volume or filter variation, other sound events, new assets.

## Acceptance

- The same inputs give the same rate; 10,000 distinct inputs stay within
  [2^(-1/12), 2^(1/12)] and produce more than one value.
- Non-creature events and ambient beds keep rate 1.0 from this function.
- The combined rate equals Doppler rate times vocal rate, inside the Doppler
  goal's clamp.
- An offline-rendering test shows a rate other than 1.0 changes the rendered
  output (duration or dominant frequency), not just a stored value.
- `scripts/checks.sh <worktree> --full` passes and the audio classes in
  `AppleHostTests` pass under `xcodebuild test`.

## Result
