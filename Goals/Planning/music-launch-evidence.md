---
id: music-launch-evidence
title: Observe the music in the launched macOS app
status: planning
priority: 35
track: noita
depends: []
blocked-by: []
areas: [audio, host]
group: audio
runner: claude
---

## Why

The music and its memory use have not been observed in a launched app: an
unattended pass is not permitted to launch the app binary, and headless runs
have audio disabled. Planning first needs a permitted way to launch it, or an
attended session.

## Acceptance

- Each scope item below is recorded with its command and output, or reported
  unverified with the reason.

## Scope

- Launch the macOS Release app and reach the title screen, runs in two biomes,
  the sanctuary and the death summary.
- Record the `[AudioEngine] music -> <key>` line for each (it prints in Debug
  builds only, so use a Debug build for the lines).
- Record `footprint` of the Noirpx process at each step, against a build from
  before the music integration, with the method.
- Audible quality (loop seams, crossfades, combat over explore_a) is a manual
  check for Nora and is not claimed by a pass.
