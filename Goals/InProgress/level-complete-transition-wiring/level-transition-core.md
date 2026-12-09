---
id: level-transition-core
title: A level ends at the bottom of the cave and the sanctuary starts clean
status: inprogress
priority: 3
complexity: 5
track: noita
depends: []
blocked-by: []
areas: [sim-engine]
runner: claude
group: level-complete-transition-wiring
---

## Why

PLAN.md pillar 4 (descent and run structure). `CaveRun.advance` completes a
level only when `character.position == world.goal`. The generator picks that
cell as the lexicographic maximum of the empty cells (rightmost empty column,
its topmost cell), where the 5×9 body cannot stand without destroying terrain.
So a level cannot be finished in normal play, and it would not be a descent.
The transition behind it also leaks level state into the sanctuary. Found by
reading code; not observed in the running app.

## Scope

Rule (product owner decision): the level completes on the first tick where the
player is alive, not in a sanctuary, and the body's bottom row is at or below
`world.extents.minY + height / 16` (32 cells for a 512-high world). Any column
counts. Death on the same tick wins. Completion latches, and no damage or death
happens between it and the transition.

- `CaveRun` applies that rule instead of the `world.goal` equality, exposes the
  cells remaining to the exit, and offers one public way to complete a level
  that the host's launch-argument hook can use.
- `enterSanctuary` leaves nothing from the previous level behind: creatures,
  biome hazards and harmful statuses are cleared, and hazards do not advance in
  the sanctuary.
- `runKills` carries through the sanctuary and the `.noSanctuary` path. Use one
  shared helper for all carried state so the two paths cannot drift.
- `docs/interfaces/cave-world-and-cave-run.md` states the rule and matches the
  code for `fallLimit` and `exitSanctuary`.

Non-goals: worldgen or generated-world changes (`world.goal` stays, unused for
completion), save format, an exit structure or portal, shop contents or prices,
the level-seed mixing, guaranteed dig-free reachability, host and HUD work
(`level-complete-transition-wiring`).

## Acceptance

- Tests through `advance()`: no completion one row above the band, completion on
  the boundary row, none in a sanctuary, none on a tick that kills the player.
- A freshly spawned run is not complete, at 1024×512 and 256×128, levels 1–8.
- After completion latches, further ticks cause no damage and no death.
- At least one test reaches the band by character movement, without setting
  `levelComplete` or placing the character at the boundary.
- A test shows that an action available at level start (painting or a starting
  spell) can open rock, and `## Result` names it. If none exists, stop and
  record the goal as blocked.
- In the sanctuary there are no creatures or biome hazards from the previous
  level, and health is unchanged over 600 sanctuary ticks when hazards were
  present before.
- `runKills` is the same in level 2 as at the end of level 1, with and without
  `.noSanctuary`.
- `## Result` reports, for 8 seeds per biome level at 1024×512, how many have an
  open 5×9-body path from spawn to the band. This is a measurement, not a pass
  threshold; if few do, add a Planning goal for reachability.
- World generation and simulation digests are unchanged, and
  `scripts/checks.sh <worktree> --quick` passes. A test that sits in the band
  for another reason is moved, not weakened.

## Result

**What changed**

- Completion rule: the level completes on the first tick where the body's bottom
  row is at or below `extents.minY + height / 16`, in any column, outside the
  sanctuary. Death wins on the same tick, including the fall-limit death.
  Completion latches: no gold, simulation, damage or death happens until
  `nextLevel` or `exitSanctuary`.
- New public API: `cellsToExitBand`, `completionBandFraction`, and
  `requestLevelComplete()` (false when dead or in a sanctuary) for the host's
  launch-argument hook. The band row itself (`exitBandY`) stays internal.
- Sanctuary: entering it clears creatures (and with them all creature
  statuses), biome hazards, their ID counters and the worm excavation counters;
  hazards neither advance nor deal damage there. The player has no status
  effects (the character has no status slots), so no harmful player status
  exists to clear.
- One carried-state helper (13 fields, including `runKills`) serves both the
  sanctuary exit and the `.noSanctuary` path.
- `docs/interfaces/cave-world-and-cave-run.md` states the rule and matches the
  code.

**Acceptance 5 (starting action):** Erase (painting `.empty`, always in the
material picker at level start) opens rock under the player and the body falls
into the opening, shown by `testStartingActionOpensRock` through
`CaveRun.paint`; the host's held-input paint path was not exercised.

**Acceptance 8 (reachability, 1024x512, 8 seeds per level):**

| Level | Biome | Reachable / 8 | Seeds reached |
|-------|-------|---------------|---------------|
| 1 | Mossy Surface | 7/8 | 1, 2, 3, 4, 5, 7, 8 |
| 2 | Collapsed Mine | 6/8 | 1, 2, 3, 4, 7, 8 |
| 3 | Coal Works | 6/8 | 2, 3, 4, 6, 7, 8 |
| 4 | Flooded Galleries | 7/8 | 1, 2, 3, 4, 5, 7, 8 |
| 5 | Frozen Vault | 7/8 | 1, 2, 3, 4, 5, 7, 8 |
| 6 | Fungal Hollow | 7/8 | 1, 2, 3, 4, 5, 7, 8 |
| 7 | Ember Shafts | 6/8 | 1, 2, 3, 4, 7, 8 |
| 8 | Crystal Lab | 7/8 | 1, 2, 3, 4, 5, 7, 8 |

This is an upper bound: a body-sized 4-neighbour flood fill that treats liquids
as passable, applies no jump or fall rules, and uses the base worldgen seed, not
`CaveRun`'s per-level seed. Seed 6 has no route on 7 of 8 levels. The Planning
goal `Goals/Planning/cave-exit-reachability.md` is filed. The measurement is
reproducible as the slow-tier test `testReachabilityMeasurement`
(`NOIRPX_SLOW_TESTS=1`).

**Showcase:** `level-transition-showcase`, `durationTicks` 41: the erase opens
the shelf at tick 11, the body falls below it at tick 13, completion latches at
tick 31, and 10 frozen ticks prove the latch (the world digest stays unchanged
while water was still moving on the latch tick). Video (21 frames, 30 fps):
/Users/nora/Noirpx-worktrees/level-transition-core/.goal/showcase/level-transition-showcase.mp4

**Digests:** `GoldenDigests` and the existing scenario fingerprints are
unchanged. The showcase's end-state fingerprint is also unchanged by the shorter
tail, because the world is frozen from the latch on.

**Unverified dimensions:** the app was not launched (no host change); no iOS
or device run. No test was shown failing on main (the write to the main
worktree was refused); that main lacked sanctuary clearing and `runKills`
carry-over rests on reading the code. The final showcase MP4's frames were not
inspected; its timeline is asserted by
`testLevelTransitionShowcaseErasesFallsAndLatchesInTheBand`. The reachability
numbers are an upper bound on the base worldgen seed. Known product limit: in
the app, reaching the band latches the run and the world freezes, because
nothing calls `nextLevel` until the sibling goal
`level-complete-transition-wiring` lands (before this change a level could not
be completed at all).

**Checks:** code review APPROVE (round 3); before delivery
`scripts/checks.sh --quick` rc 0 (xctest 2107 passed, 37 skipped;
swift-testing 31), slow tier `CaveRunLevelTransitionTests` 30 passed,
`testDeterminismMatrix`/`testDeterministicReplay` 5 passed; QA ACCEPT WITH
LIMITS; PO ACCEPT; delivered through `merge-goal.sh --checks full`.
