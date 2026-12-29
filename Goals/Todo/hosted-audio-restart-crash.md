---
id: hosted-audio-restart-crash
runner: claude
title: A failed audio player start does not crash the app or the test host
status: todo
priority: 25
complexity: 5
track: platform
depends: []
blocked-by: []
areas: [audio, host]
refinement-costs: 2.09
refinement-costs-architect: 0.88
refinement-costs-manager: 1.21
---

## Why

Sound is part of PLAN.md pillar 6 (readable, atmospheric presentation), and a
sound that cannot start must not end the game or block a delivery.

`AVAudioPlayerNode.play` throws the Objective-C exception
`com.apple.coreaudio.avfaudio`, `player did not see an IO cycle.`, which Swift
`do`/`catch` cannot catch:

- Two hosted test runs on 2026-12-23 failed with exit 65; the test host was
  relaunched 147 and 72 times on it. About nine stacks in ten come from
  `AudioEngine.startMusicTrack` (`MusicStream.start(at:)`), others from stinger
  starts, `applyAmbienceBed`, the voice pool (`drainPending`) and
  `restartPlayersAfterEngineRestart`.
- The Debug app aborted twice at music start, so the app can reach it, not only
  tests (goal `muted-launch-audio-no-io-cycle-abort`).

It is intermittent (a 1049-test run on 2026-12-24 was clean). The existing check
`started && engine.isRunning` does not prove that the device renders, and nothing
checks render progress.

## Scope

1. One throwing funnel for every player start. The raw calls are in
   `MusicStream.start(at:)`, `StingerStream.start` and the voice-pool drain of
   `AudioEngine.swift`; they serve six paths: music, ambience bed, fire loop,
   stinger, voice pool and the restart after an engine restart. On macOS and
   iOS 27 the funnel uses `playAudio()` / `playAudio(at:)`, the throwing methods
   in `AVAudioPlayerNode.h` (`play` is deprecated there from 27.0).
2. On a start error: log once; close the stinger, the fire loop and the started
   streams so their completions do not reschedule; stop the engine
   (`recoverStoppedEngine` ignores a running one) and mark it not started and
   failed; abandon the rest of the pass. The existing restart then replays the
   requested music and bed.
3. No notification is guaranteed when IO returns, so also keep at most one
   pending retry on `audioQueue`, with a growing, capped delay: `.real` engines
   only, not while interrupted, only after a player-start failure. Engine-start
   failures keep retrying on the next trigger only
   (`testFailedRestartStaysStoppedAndRetriesOnTheNextTrigger`).
4. A test seam that makes the next player starts fail.
5. Hosted tests that do not test audio output run without a real device: the
   default engine of `GameModel` becomes `.disabled` (both production callers
   pass their own), and `.skipped` engines use offline manual rendering
   (precedent: `AudioEngineMixerTests.makeOfflineEngine`). A test that needs a
   live device asks for `.real`. This does not replace items 1 to 4.
6. A time-boxed look for the trigger (no output device, locked or background
   session, no first render yet, many live engines, load). "Not found" is an
   acceptable result.

Below macOS/iOS 27 plain `play` stays, a recorded known limit (assumption: the
development Mac and the measured iPhone run 27). Covering older systems needs an
Objective-C shim target and is not part of this goal.

Unverified, to confirm first: that `playAudio` returns an error instead of
raising for a start failure. If it still raises, use a small Objective-C target
whose `@try` encloses only the play call.

Non-goals: music, bed and mix behaviour while the device works; skipping starts
when muted; the watchdog, its memory ceiling and the headroom gate.

## Acceptance

1. On macOS 27 no direct `play()` / `play(at:)` call remains outside the funnel's
   below-27 branch.
2. A real AVFAudio start failure (for example a player on a stopped engine)
   returns an error to the funnel and the test process survives.
3. With the seam, a failed start on each of the six paths leaves the engine
   stopped and marked failed, with no stream playing.
4. After the failure ends, the last requested music cue and ambience bed play
   again, both through an existing restart trigger and through the retry alone.
   At most one retry is pending.
5. `.skipped` engines and the engine of a default-constructed `GameModel` open no
   output device.
6. One full hosted run has no `player did not see an IO cycle.` line and no host
   relaunch. The crash is intermittent, so this only supports 2 to 4.
7. `## Result` states the trigger or "not found", that the app can reach it, and
   the behaviour below 27. The old code is shown failing by the recorded crash
   stacks above: no reliable way to force the condition in a test is known, and
   the old code would kill the host instead of failing a test.
