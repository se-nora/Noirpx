---
id: phased-spawn-landing-fire
title: Keep generated lava pools contained so no fire reaches the spawn-shaft landing of seed 34 at 128x64
status: inprogress
priority: 10
complexity: 4
track: sim-engine
depends: [sim-retire-scan-schedule]
blocked-by: []
areas: [worldgen]
runner: claude
---

## Why

PLAN.md: a new Cave Run must not set the player on fire for dropping down the
spawn shaft. `CaveSpawnReplayTests` replays the spawn script (60 idle ticks,
7 ticks walking left, fall until grounded) for seeds 1...64 at 256x128 and
128x64. Seed 34 at 128x64 ends `harmfulBody(tick: 85, phase: postCharacter,
cell: (-54, -29))`: fire (not burning) where the character lands, more fire
beside it and lava in the row underneath. It is pinned with a strict
`XCTExpectFailure` (`knownPhasedFailure`), in the slow-tier loop and in the
default-tier `testLiveReplayRep_34_128x64`.

Static reading during refinement (nothing was run):

- At 128x64 `CaveSpawnTemplate.landingZone` is nil for every seed, because the
  world floor is too close. The template's landing floor does not exist there.
- The footprint purge turns lava to rock, so the lava under the character must
  have flowed in. Lava writes `.fire` into its empty neighbours; fire itself
  does not spread into empty cells.
- The finished grid does not guarantee that a generated lava pool is walled:
  (1) `isProtected` keeps the floor under sand and water but not under lava, so
  a carve can remove it; (2) `removeUnsupported` runs after `sealHazards` and
  can empty lava next to lava that stays; (3) `sealHazards` leaves a side open
  when that cell is in `protectedCells`; (4) it walls only `.empty` sides, so a
  coal, wood, ice or blood side can later burn, melt or flow away. This applies
  at every world size, the shipped 1024x512 included.

## Scope

- First trace seed 34 at 128x64: which pool feeds the landing, through which of
  the gaps above, and at which tick. Gap 2 is a guess, not a finding.
- Fix it in the cave generator, not in the lava or fire rules:
  - Gap 1, 2 or 3: after `removeUnsupported`, wall every empty side and floor of
    surviving lava; where that cell is protected, turn the lava cell to rock
    instead. It must also hold after `BossArenaPlacer`'s own
    `removeUnsupported` call.
  - Gap 4: the same step also turns a burnable, meltable or liquid side or floor
    that lets the lava out into rock.
  - Do not add lava to `isProtected`: the boss arena placer uses it too.
  - Only if the sweep still fails after that, extend the landing protection for
    worlds too short for a landing zone (hazards to rock below the opening).
  - If the trace shows the lava did not leak from a generated pool, end BLOCKED
    with the finding instead of changing a material rule.
- Keep spawn, goal and world extents unchanged. No `rulesVersion` bump (saves
  take their cells from the stored chunks).
- Update the landing floor and containment text in
  `docs/interfaces/cave-world-and-cave-run.md`, including that short worlds may
  have no landing floor.
- Non-goals: lava or fire behaviour, the streamed world (it does not use the
  spawn template), and lava that escapes later because play or a reaction
  removed its wall.
- Showcase: sandbox scenarios are authored worlds, not generated caves. If none
  fits, say so in `## Result`.

## Acceptance

- `knownPhasedFailure` and its `XCTExpectFailure` are removed.
  `testLiveReplayRep_34_128x64` (default tier) and all 128 combinations of
  `testLiveReplayAllSeedsAndSizes` (slow tier) pass with the same seeds, sizes
  and harmful-material set. `RED ON MAIN` is shown for the unpinned seed 34
  replay (if main no longer fails it, `## Result` says so).
- A default-tier, generation-only test: at 128x64 for seeds 1...64, and at
  256x128 for a few seeds, no lava cell of the finished grid has an empty cell
  beside or below it. `## Result` says whether it fails on main.
- A slow-tier sweep of the same check: seeds 1...64 at 256x128, and at least
  seeds 1...4 at 1024x512 for levels 1...8, the boss arena level included.
- A test on a small hand-built grid: an empty side becomes rock, and lava
  beside a protected empty cell becomes rock. If gap 4 applies, one more case
  for it.
- Spawn, goal and extents are unchanged for every swept seed; the existing
  world-generation, boss arena, structure, nest placement and biome material
  tests stay green (lava has not vanished).
- `## Result` names the pool, its escape path and the tick; lists which seeds'
  caves changed per size; and justifies every moved expectation
  (`GoldenDigests.swift`, whose `phasedTable` lines are edited by hand, the
  `CreatureDefensesTests` literal, cave-based scenario fingerprints). The
  streamed goldens are unchanged.

## Result

(not started)
