---
id: music-stinger-host-flow-tests
title: Host-level tests for the run stinger flows
status: inprogress
priority: 40
complexity: 3
epic: audio
depends: [music-stinger-hooks]
blocked-by: []
areas: [app-host, host]
runner: claude
---

## Why

`MusicMomentDetector` is tested frame by frame, but how `GameModel` feeds it
frames in the real run flows (sanctuary exit, perk pick, Daily Run start,
Continue) is not. PLAN.md pillar 6 stingers must fire once per moment in the
host, and a regression in the wiring would stay silent until someone listens.

## Scope

- `AppleHostTests` only; no production change.
- Reuse the helpers from `LevelCompleteTransitionTests`, `SanctuaryPerkHostTests`
  and `GameModelStingerTests` (stinger log lines `stinger start|replace <key>`
  with the skipped engine).
- Optional follow-up, only if cheap: a failed restart or new-run build while
  the old run is at level 1 can play a stray `sting/run_start`. Fix it in the
  host and pin it with a test; otherwise leave it recorded here.

## Acceptance

- A Cave Run that reaches the sanctuary and exits it logs exactly one
  `sting/level_complete` and no `sting/run_start`.
- Taking a perk logs exactly one `sting/perk_taken`.
- Starting a Daily Run logs `sting/run_start`.
- Continue (resume from pause) logs no stinger.
- No showcase: tests only.

## Result

Five hosted tests in `AppleHostTests/GameModelStingerTests.swift` pin the
stinger flows through `GameModel`; no production change.

- Sanctuary reached and exited: one `sting/level_complete`, played on leaving
  the sanctuary, and no `sting/run_start` beyond the one from the run start.
- Taking a perk: one `sting/perk_taken`, also when a pause falls between the
  choice and its frame.
- Daily Run start: `sting/run_start`. Continue from pause: no new stinger.

Each new test failed under a temporary break of the wiring in `GameModel`.
The 15 stinger tests pass on `main` with `pause-on-focus-loss` included.
Visual check PASS (sanctuary, perk, Daily Run, pause, Continue).

Short chain: complexity 3, tests only. Showcase: none, tests only.

Not verified: audible playback (the tests use the skipped audio engine and
the headless check plays no sound).

Left unfixed (optional follow-up): a failed restart or new-run build while the
old run is at level 1 can play a stray `sting/run_start`. From reading the
code: the detector is reset before the build, and on failure the old run stays
installed. Not reproduced. The fix is not cheap to pin, because there is no
test hook for a failed run start and the error signal is asynchronous.
