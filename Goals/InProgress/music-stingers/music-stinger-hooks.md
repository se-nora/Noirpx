---
id: music-stinger-hooks
title: Detect the stinger moments in the host
status: inprogress
priority: 30
complexity: 4
track: noita
depends: [music-stinger-playback]
blocked-by: []
areas: [audio, host, app-host]
group: music-stingers
runner: claude
---

## Why

PLAN.md pillar 6. The host sees the run only through bundles and screens; the
moments that deserve a stinger (run start, level exit, perk pick, new best,
death) are not detected anywhere.

## Scope

Files: a pure `MusicMomentDetector` next to `AppleHost/MusicDirector.swift`,
`AppleHost/GameModel.swift` (the call beside `acceptRunFrame`, about line 1682),
`AppleHostTests`, `docs/interfaces/host-and-input.md`.

1. Moments, each fired once on the edge:
   - `run_start`: the first accepted playing frame of a new run or a restart:
     `bundle.runGeneration` changes and `bundle.level` is 1. A seed change alone
     is not the rule, because a restart keeps the seed; `runGeneration` alone is
     not either, because it also bumps on a load, the next level and a sanctuary
     exit (`AppleHost/SnapshotBundle.swift`, `runGeneration`).
   - `level_complete`: `bundle.level` increases within a run.
   - `perk_taken`: `bundle.activePerks.count` increases.
   - `death`: `appScreen` becomes `.died`.
   - `new_best`: at death, `sessionBestDepth` (`GameModel.swift:1774`) exceeds the
     value from before the run and that earlier value is above zero; it plays
     instead of `death` for that moment.
2. No moment fires on a loaded save's first frame, in the sandbox, or on streamed
   runs.
3. The detector is pure (input: previous and current frame values; output: an
   optional stinger key); `GameModel` passes a returned key to
   `AudioEngine.playStinger` from `music-stinger-playback`.

Non-goals: boss moments, playback, daily-best recording
(`daily-best-depth-recorded`).

## Acceptance

- Detector tests feed frame sequences and assert exactly one stinger key per edge
  and none otherwise: a new `runGeneration` at level 1 gives `sting/run_start`,
  with a new seed and with the same seed, and a new `runGeneration` at level 2
  or in the sanctuary does not; level 1 to 2 gives
  `sting/level_complete`; perk count 0 to 1 gives `sting/perk_taken`; death with a
  deeper session best gives `sting/new_best`, otherwise `sting/death`.
- A first frame of a loaded run, a sandbox frame and a streamed frame give none.
- Existing `GameModel` and music tests pass unmodified.

## Result

GameModel now plays the five run stingers through a pure `MusicMomentDetector`
(AppleHost/MusicMomentDetector.swift): `sting/run_start` on the first level-1
frame outside the sanctuary after a run start, `sting/level_complete` when the
level rises (at sanctuary exit), `sting/perk_taken` when the perk count rises,
and `sting/death` or, if the session best depth was above 0 and rose,
`sting/new_best` when the death screen appears. At most one stinger plays per
frame, in that priority order (death or new best first). Streamed runs and the
sandbox play none. The first frame after a completed load is a silent baseline,
and a failed load keeps the old run silent. The moment table is in
docs/interfaces/host-and-input.md. Tests: MusicMomentDetectorTests (29) and
GameModelStingerTests (8 host tests driving real restarts, new seeds, return to
title, loads, failed loads and the sandbox).

Deviation: run start is not detected from a `runGeneration` change. The host
resets the detector at every run start (restart, new run, return to title), and
the next frame at level 1 outside the sanctuary plays `sting/run_start`. The
reason is that SimulationWorker bumps `runGeneration` before decoding a Cave Run
save, so a failed load continues the old run under a new generation and cannot
be told apart from a new run. Restarts with the same seed and with a new seed
behave as the goal asked, and a new generation at a deeper level or in the
sanctuary still plays nothing.

Showcase: exempt. Audio and host wiring only, with no visible or gameplay
change, and a showcase video carries no audio.

Evidence: code review APPROVE (two rounds), 109 hosted tests in 7 suites with 0
failures, `scripts/checks.sh --quick` with the warning gate passed, Release
build and headless title and streamed-run captures passed (no render
regression); the merge gate runs the full suite.

Unverified: `sting/new_best` cannot play in the app until
`session-best-death-latch` lands (`runDeathCaptured` is never cleared), so it is
proven only at detector level. `level_complete` and `perk_taken` are proven at
detector level only; there is no host test of the sanctuary flow, a Daily Run
start or Continue (resume). `run_start` can play spuriously if a restart or
new-run build fails while the old run is at level 1. No stinger was heard: the
headless runs are silent and the host tests check the `stinger start|replace
<key>` log lines with the skipped engine. There is no iPhone evidence.

Full-suite finding. The first full delivery run crashed 12 hosted tests: the run-start stinger connected its player into the running master mixer, and the next pooled sound-effect voice then raised 'player started when in a disconnected state'. That would also have crashed the app on the first sound effect after a stinger. The stinger now plays through its own mixer connected to the master before the engine starts (AppleHost/AudioEngine.swift, commit 00ca7423f), with a reproduction test that crashed the process before the fix (AudioEngineStingerTests.testRealEngineVoicePlaysAfterAStingerWithoutRaising) and a topology test. The twelve previously failing tests pass. Not verified by ear: the stinger's loudness through the extra unity-gain mixer stage.
