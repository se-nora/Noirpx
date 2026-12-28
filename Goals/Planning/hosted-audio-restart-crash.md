---
id: hosted-audio-restart-crash
runner: claude
title: Starting music does not crash the host when the audio device runs no IO cycle
status: planning
priority: 25
complexity: 5
track: tooling
depends: []
blocked-by: []
areas: [audio, host]
---

## Why

Two hosted test runs on 2026-12-23 failed with exit 65, which blocks deliveries.
The test host died again and again on the same uncaught exception and was
relaunched 147 and 72 times:

    *** Terminating app due to uncaught exception
    'com.apple.coreaudio.avfaudio', reason: 'player did not see an IO cycle.'

`AVAudioPlayerNode` throws it from `play`. In about nine crash stacks in ten the
calling app function is `AudioEngine.startMusicTrack` (through
`MusicStream.start(at:)`). Others come from stinger starts
(`StingerStream.start`), `applyAmbienceBed`, the voice pool (`drainPending`)
and, twice in one run, `restartPlayersAfterEngineRestart`. So the engine-restart
path is not the main one: starting a music track is.

It is intermittent: a run of 1049 tests on 2026-12-24 had no such crash. Whether
the app can hit it outside tests is not verified; if it can, the game quits.

`AudioEngine` already checks that the engine is running before it starts a music
track or bed. The exception came anyway, so that check is not enough. It is an
Objective-C exception, which Swift `do`/`catch` cannot catch.

Related: `audio-route-change-recovery` (merged in 0.401.0) reuses the resume
restart path (`restartPlayersAfterEngineRestart`) for device and route changes.

## Scope

1. Find the condition: which audio device state, load or number of live engines
   makes a running engine deliver no IO cycle.
2. Make every `play` call in `AudioEngine.swift` and `MusicStream.swift` survive
   it: music, ambience bed, stinger, voice pool and the restart path. The engine
   counts as stopped and the existing recovery replays the requested music and
   bed later.
3. Say whether the app can reach the condition outside tests.

Decide during refinement: whether hosted tests that do not test audio output
should run without a real audio device. That alone does not close this goal if
the app can reach the condition.

Non-goals: the music, bed and mix behaviour while the device works; the
watchdog, its memory ceiling and the headroom gate.

## Acceptance

1. A test or an injected condition makes the old code throw `player did not see
   an IO cycle.`, and the same test passes with the fix.
2. After that condition ends, the requested music and ambience bed play again.
3. A full hosted run has no `player did not see an IO cycle.` line in its log
   and no host relaunch. Because the crash is intermittent, this supports
   criterion 1 and does not replace it.
4. `## Result` says whether the app can reach the condition outside tests, or
   that this stays unverified.
