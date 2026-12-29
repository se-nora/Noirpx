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

A final generation pass (`CaveWorldGenerator.containLava`) now keeps every
generated lava pool walled: an open or loose neighbour beside or below becomes
rock, or the lava cell does where that neighbour must stay empty. Seed 34 at
128x64 and all 128 live-replay seed and size combinations pass, and
`knownPhasedFailure` is gone.

**Trace (unchanged generator, seed 34 128x64).** A generated 3-cell pool at
grid (22,10)-(24,10), world (-42..-40,-22), had gold powder on its left side
(gap 4: only empty sides were walled). The gold slid off on the stamp tick.
Lava was at grid (20,10) at tick 1, (17,8) at tick 4, (16,2) by tick 10 and
(10,2) by tick 27, and it wrote fire at grid (10,3), world (-54,-29), where the
body stands at tick 85. That side is now rock and the lava does not move.

**Red on main.** `testLiveReplayRep_34_128x64` without the pin:
`Harmful body at tick 85 phase postCharacter cell CellPosition(x: -54, y: -29)
for seed 34 128x64`. The new containment sweep also fails on the unchanged
generator (31 failures at 128x64, 2 at 256x128, plus the drain test). The
narrower check in the acceptance text (an empty cell beside or below lava)
passes on main in the default tier (128x64 seeds 1-64, 256x128 seeds 1-4); over
256x128 seeds 1-64 it finds 5 cells. The default-tier test therefore checks the
stricter holding rule below, which fails on main mainly through powder beside
lava (29 of 64 worlds at 128x64).

**What counts as holding lava.** Static, not flammable, no melting point:
solid, sanctuary wall, crystal, sandstone, dense rock, volcanic rock, metal,
glass. Every powder, other liquid, burnable or meltable cell beside or below
becomes rock, and so does gunpowder in any of the 8 neighbours. Powders go
beyond the scoped list because they slide on the first ticks. If new walls
would close a route from spawn (goal cell, body-sized to goal, boss door), the
leaking lava turns to rock instead; no swept world needed that.

**Changed caves** (spawn, goal, extents, termination, arena and structures are
equal in every compared world):

- 128x64, 31 of 64 seeds: 2,5,6,8,9,10,17,18,20,21,24,25,27,28,33,34,38,42,43,
  44,45,47,49,51,52,54,55,56,57,58,64
- 256x128, 49 of 64 seeds: 1,4,5,6,7,10,11,12,13,15,16,17,18,20,21,23,25,26,27,
  29,31,33,35-58,60,61,62
- 1024x512, seeds 1-4 for levels 1-8: every world except seed 3 level 1

| | 128x64 | 256x128 | 1024x512 |
|---|---|---|---|
| Lava cells, main to branch | 226 to 226 | 619 to 616 | 5314 to 5293 |
| Gold cells | 1322 to 1306 | 3271 to 3230 | 14358 to 14141 |
| Powder beside lava | 39 to 0 | 82 to 0 | 549 to 0 |

No route (goal cell, body to goal, boss door, exit band) changed. One creature
placement differs (seed 4 level 6 has one more spitling); hazards are equal.

**Moved expectations** (each world changed only through containment):

- `GoldenDigests.phasedTable`: 128x64 seeds 42 and 64 and 256x128 seed 42, whose
  caves are in the changed lists.
- `SnapshotDigestPinTests.cavePhasedPins`: one gold and two ice cells in that
  world became rock.
- `SanctuarySaveFixtureTests` bytes and session digests and
  `CreatureRelationsSaveTests` hash (same world): one ice, one sand and one
  slime cell became rock; byte count and save format are unchanged.
- `CaveStructureTemplateTests`: level fingerprints and no-structure values for
  seeds 42 and 7.
- `SimBenchmarkAllocationRunTests`: the 1024x512 seed 42 digest. It and the
  creature-relations hash pass with their old values when containment is off.
- The streamed goldens, the `CreatureDefensesTests` literal and the scenario
  fingerprints did not move.

**Verification.** `NOIRPX_WARNING_GATE=1 scripts/checks.sh <worktree> --quick`:
5235 passed, 63 skipped, app and package warning gates passed. The slow-tier
containment and replay sweeps passed. Debug and Release macOS builds passed, the
muted app ran and was closed, and a headless Cave Run (seed 42) loaded.

**Showcase.** None: sandbox scenarios are authored worlds and this change is in
cave generation.

**Still possible after generation:** a gunpowder blast reaching a wall, acid or
magic liquid changing a wall from outside, and burnables above or diagonal to a
pool catching fire. No swept world exercises the route fallback (hand-built
tests do). No device or performance measurements (the new generation pass
included), and loading a save made before this change was not tested directly.
