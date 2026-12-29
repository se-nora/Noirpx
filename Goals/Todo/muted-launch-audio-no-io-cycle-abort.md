---
id: muted-launch-audio-no-io-cycle-abort
runner: claude
title: A muted launch survives a failed audio start and unmutes to the current music
status: todo
priority: 26
complexity: 2
track: platform
depends: [hosted-audio-restart-crash]
blocked-by: []
areas: [audio]
refinement-costs: 2.09
refinement-costs-architect: 0.88
refinement-costs-manager: 1.21
---

## Why

A Debug build launched with `--muted` from an unattended session aborted twice
within 15 seconds on `player did not see an IO cycle.` (`AudioEngine.setMusicCue`
-> `applyMusicCue` -> `startMusicTrack` -> `MusicStream.start(at:)`), seen on the
branch of goal `streamed-tick-time-regression`, whose change does not touch
audio. Every launch check of the loop uses `--muted`, and sound is PLAN.md pillar
6. `--muted` only starts the router muted: the engine is still `.real` and every
player starts at volume 0.

## Scope

- The crash itself is fixed by `hosted-audio-restart-crash` (failure handling,
  retry, test seam). Deliver this goal with it or after it.
- Add the muted case: a test with a muted router and an injected start failure,
  and a scripted muted launch.
- Muted engines keep starting players: unmuting only rewrites volumes, so
  skipped starts would leave the music silent until the next cue.

Non-goals: a different mute design; a machine without working output as a
supported setup beyond not crashing.

## Acceptance

1. A scripted `--muted` launch from an unattended session is still running 60 s
   after the title music starts, and is then closed by the script. `## Result`
   says whether a start failure was logged.
2. With an injected start failure on a muted router, the engine recovers, and
   unmuting makes the current cue audible without a cue change.
3. With working output, music still starts for each cue (existing music tests
   pass).
