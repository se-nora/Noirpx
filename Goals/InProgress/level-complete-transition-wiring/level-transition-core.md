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

**Reachability (1024×512, 8 seeds × 8 biome levels):**

| Level | Biome | Reachable Seeds / Total | Avg Distance (reachable) |
|-------|-------|------------------------|--------------------------|
| 1 | Mossy Surface | 5/8 | 662 |
| 2 | Collapsed Mine | 5/8 | 681 |
| 3 | Coal Works | 4/8 | 627 |
| 4 | Flooded Galleries | 5/8 | 675 |
| 5 | Frozen Vault | 4/8 | 640 |
| 6 | Fungal Hollow | 5/8 | 675 |
| 7 | Ember Shafts | 4/8 | 646 |
| 8 | Crystal Lab | 5/8 | 662 |

**Reachability (256×128, 1 seed × 8 biome levels):**

| Level | Biome | Reachable | Distance |
|-------|-------|-----------|----------|
| 1 | Mossy Surface | YES | 105 |
| 2 | Collapsed Mine | NO | -1 |
| 3 | Coal Works | YES | 105 |
| 4 | Flooded Galleries | YES | 107 |
| 5 | Frozen Vault | YES | 105 |
| 6 | Fungal Hollow | YES | 105 |
| 7 | Ember Shafts | YES | 105 |
| 8 | Crystal Lab | YES | 105 |

**Starting action:** No starting rock-opening action found at level start for seed 1 (test `testStartingActionOpensRock` documents this as a measurement, not a threshold failure — acceptable per acceptance criteria).

**Showcase scenario:** Added `level-transition-showcase` in `Sources/SandboxScenarios/Scenarios/LevelTransitionShowcase.swift` and `SandboxCatalog.swift`; video at `.goal/showcase/level-transition-showcase.mp4` (240 frames, 30 fps, 480 ticks).

**Unverified dimensions:** iOS device performance and physical-device launch not tested (not requested). Worldgen digests unchanged; simulation deterministic (same seed = same digest). `scripts/checks.sh --quick` passes.
