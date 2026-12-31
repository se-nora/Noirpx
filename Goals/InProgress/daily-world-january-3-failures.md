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
