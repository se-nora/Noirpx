---
id: phased-spawn-landing-fire
title: Keep fire off the spawn-shaft landing floor of seed 34 at 128x64 under the phased pass
status: planning
priority: 10
complexity: 4
track: sim-engine
depends: [sim-retire-scan-schedule]
blocked-by: []
areas: [worldgen, sim-rules]
runner: claude
---

## Why

`CaveSpawnReplayTests.testLiveReplayAllSeedsAndSizes` replays the spawn
script (60 idle ticks, 7 ticks walking left, fall until grounded) for seeds
1...64 at 256x128 and 128x64. Under the phased material pass, the only pass
since `sim-retire-scan-schedule`, one of the 128 combinations fails: seed 34 at
128x64 ends `harmfulBody(tick: 85, phase: postCharacter, cell: (-54, -29))`.
The cell is fire (`fireElapsed` 30, not burning) on the landing floor 39 rows
below the spawn at (-47, 10), with more fire beside it and lava cells in the
floor row underneath. The last digest of that replay is `819c09404281ce60`.

The same replay under the retired scan pass descended 39 rows (digest
`8d98aa621e7b293e`), and seed 34 at 256x128 descends 41 rows under both
passes, so the phased rule order puts fire on this landing floor where scan did
not. Main's app host already ran every Cave Run phased (at 1024x512), so this
is existing phased behaviour that the slow tier now exposes, not a regression
of the retirement.

The combination is pinned with a strict `XCTExpectFailure` that matches only
this failure message, in the slow-tier loop and in the default-tier
`testLiveReplayRep_34_128x64`; every other seed and size stays binding.

## Scope

- Find why fire burns on this landing floor at tick 85 under the phased pass
  (what ignites, and how long the fire lasts), and whether the spawn template's
  landing floor guarantee ("one body height below the shaft, never in lava")
  needs to hold against fire spreading from lava next to it.
- Fix it in the cave generator (landing floor or its surroundings) or in the
  rule that spreads the fire, whichever keeps the rules simplest, and sweep
  seeds 1...64 at both sizes afterwards.

## Acceptance

- `testLiveReplayAllSeedsAndSizes` and `testLiveReplayRep_34_128x64` pass
  with the `knownPhasedFailure` pin removed, the same seeds, sizes and
  harmful-material set.
- A generator change re-pins the cave digests it moves; a rule change moves
  the phasedTable pins, golden digests and scenario fingerprints and bumps
  `rulesVersion`, re-recorded with `scripts/regenerate-golden-digests.sh`;
  every moved expectation is justified.

## Result

(not started)
