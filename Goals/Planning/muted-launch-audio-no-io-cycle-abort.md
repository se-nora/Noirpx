---
id: muted-launch-audio-no-io-cycle-abort
runner: claude
title: The macOS app aborts at music start when audio has no IO cycle
status: planning
priority: 30
track: platform
depends: []
blocked-by: []
areas: [audio]
---

## Why

A Debug build launched with `--muted` from an unattended session aborted twice
within 15 seconds with `com.apple.coreaudio.avfaudio`, `player did not see an
IO cycle.` The stack goes `AudioEngine.setMusicCue` -> `applyMusicCue` ->
`startMusicTrack` -> `MusicStream.start(at:)` (`AppleHost/MusicStream.swift`).
It was seen on the branch of goal `streamed-tick-time-regression`, whose change
does not touch audio. Whether it happens on a machine with working audio output
was not checked.

## Scope

- Reproduce on current `main` and find the condition (no output device, locked
  or background session, engine not yet rendering).
- The app must keep running without sound in that condition, and `--muted`
  must not start a music player that can abort it.

## Acceptance

- A test or a scripted launch shows the app staying alive when the audio engine
  gets no IO cycle.
- With working output, music still starts for each cue.
