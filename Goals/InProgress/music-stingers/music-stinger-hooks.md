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
