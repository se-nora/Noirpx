---
id: daily-world-january-3-failures
title: Make the daily world of January 3 pass every test
status: inprogress
priority: 1
epic: world
depends: []
areas: [worldgen, streaming, tests-infra]
runner: claude
complexity: 4
---

## Why

World tests start from the day's seed. On 2027-01-03 (UTC) that is 3643178617114598178, and two tests fail there on
`main` (6aa3c91e0), so from that day the merge checks would stop every delivery:

- `StreamedRunTests/testSpawnOnPadInsideSpawnRoomAndResident`: the Streamed Run has no floor under the start.
  `StreamedRun.spawnPadPosition(generator:)` looks for a clear stretch of floor in row `spawnFloorY` of the spawn room.
  When there is none it places the witch in the middle in mid-air, and she falls as the run begins. This is a fault in
  the game.
- `MetalRendererTests/testExitBandMarkerInFollowCameraRunLiesUnderTheHUD`: in Cave Run the test digs a shaft under the
  start and drops her through it; she ends at row 194 instead of -164 or lower. The cause is not known.

## Scope

- Measure first, over 2,000 fixed seeds and the daily seeds of 2026-12-31 to 2027-01-04: how many worlds have no clear
  stretch for the 5 x 9 body and for a 7 x 16 body, how far she falls there and what it costs in health.
- Every streamed world gets a start on solid ground. The rule is written in terms of `FixtureCharacter`'s size, because
  `larger-witch-body` makes her 7 x 16. A world that has a stretch today keeps its start.
- Find what stops her in the second test. A fault in the game is fixed; a weakness of the test's shaft is fixed in the
  test without loosening what it checks.
- Non-goals: the rest of the way down (`streamed-descent-survivable-route`), pinning or skipping a seed, changes to
  damage.

## Acceptance

- Both tests pass with `NOIRPX_WORLD_SEED=3643178617114598178` and with the current day's seeds.
- A test shows that she starts on solid ground and stays there without input, in the worlds found without a stretch
  (at most five committed) and in `DailyWorld.seeds`.
- Over the 2,005 measured worlds none is left without a start on the ground, for either body size, and every world
  that had a stretch keeps its start position; the figures are in `## Result`.
- If generated terrain changes, `terrainVersion` and the affected fingerprints and digests follow, and `## Result` says
  which saves are refused.
- The package, slow and hosted suites pass once with seed 3643178617114598178.
- It is on `main` before 2027-01-03 00:00 UTC.

## Result

Every streamed save made before this change is refused ("other game version"), also where the world
did not change: `terrainVersion` is 7, and every save of terrain version 6 or older is refused. For Cave Run saves
this change refuses nothing new; it additionally loads a save whose wand casts or recharges past its last slot. The
versions of the rules (39), the Cave Run format (11), the streamed format (10) and the digest (24) are those of `main`.

### Causes

- **No floor under the start (game).** The start looked for a clear stretch as wide as the witch in one row
  of the spawn room, the row at depth 72. In 6 % of the worlds there is none, and she was placed in the room's middle in mid-air.
  The generator now plans one spawn pad per world: her width by one cell in that row, inside the room and
  outside the guide corridor, where the fewest cells have to be added. A stretch that exists needs none,
  so it stays the start and the terrain does not change.
- **Unfinished shaft (test).** The exit-band test emptied the whole shaft in advance with 148 paints per tick, the
  whole spell command budget. In the January 3 world a creature died nearby at tick 3, its remains took 11 commands of
  the budget, and the last 11 shaft paints were dropped. Nine cells stayed rock and she stood on one. The four hosted
  test classes that make her fall to the exit band now share `fallOneTick` (`AppleHostTests/ExitShaft.swift`), which
  `cave-room-for-larger-witch` had introduced in one of them: it clears the rows under her on every tick
  (28 paints), as the worker's exit-shaft job does.
- **Third failure, not known when the goal was written (test).** Three tests took for granted that
  creatures are planned near the start. That is false in about one world in fifty (15 of 681 measured
  before the change, 16 after). January 3 joined them because its start moves to the pad, off the room's
  center. These tests now run the starting seed and then further daily worlds up to the first that plans creatures
  there, and check in each world whether creatures are listed (`DailyWorld.seedsThroughStartCreatures`).
- **Fourth failure, found on the caves code (test).** `StreamedSanctuaryGenerationTests/testPlannedBodyDescendsThroughTwoBoundaries`
  centered a 7 x 16 body on the 5-wide start. Where the start lies at the side of the spawn room, as the pad of
  January 3 does, that body stood in the wall. The test now moves it to the nearest place inside the room. The
  unchanged test also fails without this goal in worlds whose own floor lies at the side (seed 8123155698123283878;
  7 of the 1,882 worlds with a floor).

- **Fifth failure, also on `main` (game rule).** `SaveResumeTests/testResumeWithWandCooldowns`: while a wand's last
  slot casts, and through the recharge after it, its next slot equals the wand's capacity. The save decoder and
  `CaveRun.restore` refused that value. Both now use one rule (`RunSaveState.validateNextSlotIndex`): at most the
  capacity, and below it when the wand is idle. Real Cave Run saves always write an idle wand at slot 0, so no player
  met this. The streamed save does not store the field. No format, rules or digest version changes: the layout is
  the same and every save that loaded still loads.
- **Sixth failure, caused by the new start (tests).** The January 3 pad lies at the left side of its room, with
  the wall directly beside it, so walking left goes nowhere. The hosted input test expected to move both ways; it now checks
  that the left run ends left of the right run. Two more tests assumed an open right side and failed in a world
  with the wall there (seed 16060555265639618666): the scripted witch body test and the hosted one-shot input test.

### The new test

`StreamedSpawnPadTests` runs five worlds of the day: the first four of `DailyWorld.seeds`, and the first
later seed of the same sequence whose terrain has no floor of its own (at most 500 are tried; finding none
fails by name). It checks that this world gains cells and that worlds with a floor gain none. The fifth world of
`DailyWorld.seeds` gives way to the one without a floor, because a committed test may use five worlds at most; all five
seeds of each of 40 days were played outside the committed tests.

### Figures (2,000 fixed seeds and the daily seeds of 2026-12-31 to 2027-01-04)

| | 5 x 9 body | 7 x 16 body |
|---|---|---|
| worlds without a stretch, before | 123 (6.13 %) | 141 (7.03 %) |
| fall there, min / median / max cells | 54 / 151 / 2,504 | 48 / 147 / 2,489 |
| health lost there, median / max | 25 / 2,800 | 24 / 2,782 |
| fatal falls | 28 | 29 |
| worlds without a start on the ground, after | 0 | 0 |
| worlds with a stretch: start and terrain unchanged | 1,882 of 1,882 | 1,864 of 1,864 |

Walls directly beside the start, in the same 2,005 worlds:

| | 5 x 9 before | 5 x 9 after | 7 x 16 before | 7 x 16 after |
|---|---|---|---|---|
| left side only | 3 | 6 | 6 | 16 |
| right side only | 4 | 16 | 4 | 20 |
| both sides | 0 | 0 | 0 | 0 |
| cannot walk left / right, step-up counted | 3 / 4 | 6 / 10 | 4 / 4 | 14 / 15 |
| cannot walk either way | 0 | 0 | 0 | 0 |

- After the change every start has at least 6 cells to walk toward the guide corridor. In the 48 worlds with
  a side closed within 6 cells, the 5 x 9 witch was also walked both ways in the game's own run: she moved in all.
- Cells added in the 123 worlds (5 x 9): 1 cell in 11, 2 in 7, 3 in 9, 4 in 5, 5 in 91.
- For the 7 x 16 body the planning rule was run at that width on the same rows; the built terrain is
  that of the 5 x 9 body.
- Daily seeds, 5 x 9: only 2027-01-03 has no stretch (fell 156 cells, lost 26 health). At 7 x 16 also
  2027-01-04 (784 cells, fatal).
- Compared with 1ca412766 (the caves branch): start position and the terrain in 401 columns by 400 rows around the
  start. In all 2,005 worlds the terrain without the pad equals that of 1ca412766.
- No pocket material lies within 23 cells of any pad.
- Exit shaft over 41 seeds: the band latched after 156 ticks with the run still playing in all.
- Both bodies pass from the start through the first two rooms in 329 worlds: the 200 of the 40-day check, the 123
  without a floor of their own and the 7 with it at the room's side (one world is in two groups).

The world count, the wall counts with the 48 played worlds, and the 40 days of standing still were measured again
with the heat model of `main` (bfd64bb9c). Their logs are byte-identical to the earlier ones: no figure moved.

### Pins

Recorded again on `main` 11274f6f3 with this change:

- Generator fingerprints, three worlds. Heat model: generated cells now carry a temperature. This change: the sample
  has one more chunk (the pad's) and a third world with an added pad. Over the nine chunks `main` samples, the merged
  code gives exactly the two values of `main`, with and without the pad.
- Scenario fingerprint `streamed-start-floor`: `522b56d066b428c4` before the rebase, `6ea3114cac7fcd2d` now. Only the heat
  model and its digest version moved it: materials, motion, creatures, position and health are equal in all 120 ticks.
- No golden digest and no other scenario fingerprint moved from the values of `main`. Of the recorded seeds of replay,
  fingerprint and headless-route worlds, only two gain pad cells (5 each): `0x5717_EA3D_0000_0042`
  (`StreamedWorldReplayTests`) and 28 (the `streamed-corridor` route, which starts far below).

### Evidence

All on bfd64bb9c (on `main` 11274f6f3) unless another head is named. Logs, captures and the showcase video are kept in
`/Users/nora/Noirpx-worktrees/witch-noita-size/.goal/january-evidence/` until that worktree is pruned.

- `scripts/checks.sh <worktree> --full` with the January 3 seed: passed in one run (5,668 XCTest passed, 11 skipped;
  67 Swift Testing passed; hosted 1,172 passed, 1 skipped; ThreadSanitizer replay without a warning).
- Slow tier on, with the seed of 2026-12-31 and with the January 3 seed: the save, wand, streamed, territory,
  start-exclusion, replay and digest-pin classes, all presentation and all scenario tests (2,434 passed, 15 skipped
  each); five hosted classes (95 passed each). With seed 16060555265639618666 (wall on the right): the streamed and
  start classes and `SaveResumeTests` (471 passed, 2 skipped) and seven hosted classes (123 passed).
- Quick check with the warning gate, seed of 2026-12-31: passed.
- 2,005 worlds, their walls, and five worlds of each of the 40 days from 2026-12-31: in all 200 she stood still for
  600 ticks.
- App, muted and headless, no input: seed 3643178617114598178 stays at (8602, -72) and seed 18062509644248692625 at
  (8094, -72), both with health 100, for 568 and 404 ticks.
- Showcase: `streamed-start-floor.mp4`.
- QA, muted and headless, four worlds: she starts on a floor with health 100, stays there without input, casts, and lands
  on it again after a jump; Save and Quit, relaunch and Continue give the same position. In the January 3 world she also
  dug beside her and into the floor. A save of terrain version 5 and one patched to 6 are refused with "save is from
  another game version". A plain jump from the start costs 2 to 6 health, also in a world this change does not alter; it
  was not compared with `main`.

### Not verified

- Not repeated after the heat model: the exit shaft over 41 seeds and the passage of both bodies through 329 worlds.
- The cost of planning the pad (one 97-cell row per generator) was not measured.
- 7 x 16 was checked for the planning rule and for room to pass only, not in a running game.
- The pad can be a small slab above a deep drop: the first step off it can still hurt or kill
  (`streamed-descent-survivable-route`). In the January 3 world one second of walking right falls into the shaft and
  costs 7 health.
- No physical iPhone.
