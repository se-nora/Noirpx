---
id: cave-run-creature-habitat-gaps
title: Give Cave Run's never-placed creature rows somewhere to spawn
status: todo
priority: 39
complexity: 5
epic: creatures
depends: [creature-roster-breadth]
blocked-by: []
areas: [entities, worldgen, streaming]
runner: claude
refinement-costs: 1.69
refinement-costs-architect: 0.57
refinement-costs-manager: 0.97
refinement-costs-po: 0.15
---

## Why
Players meet fewer creatures than the roster lists: slimeskimmer places nothing in Cave Run (levels 1, 4, 6), crystalstalker places nothing on levels 5 and 8, and emberwing on level 3 rounds to a budget of 0. Serves PLAN.md pillar 3 (Hostile caves).

## Scope
Fix spawn rules and roster rows; terrain is unchanged.

Causes, read from code and not yet measured:
- `inSlime` needs slime in the floor row, but every floor cell must block a character and slime does not (`CreatureSpawn.swift`).
- crystalstalker level 5 needs a ceiling within 2 rows and ice within 2 cells, which `placeIce` (open floors) rarely gives together, and 1 x 0.8 x 0.6 rounds to 0 in the usual deep band.
- crystalstalker level 8 needs a ceiling and crystal; crystal was found only in structure stamps inside a rock ring.

Changes:
- `inSlime` becomes slime within 2 cells of the body, on a blocking floor (as `inIce` works).
- crystalstalker level 5: drop `onCeiling`, keep `inIce`, depthScaling 0.8 to 1.0. Level 8: plain `validFloor`.
- Remove the level 1 slimeskimmer row (level 1 is pinned at 3 attackers and has 3; slimeskimmer stays on levels 4 and 6).
- Remove the level 3 emberwing row (it rounds to 0 in both worlds).
- Keep bounder level 1 and skitter level 2: they round to 0 in Cave Run but place in the streamed world.

Files: `CreatureSpawn.swift`, `CaveBiomeRoster.swift`, `CreatureRosterBreadthTests`, `StreamedCreatureSpawnPlanTests`, `docs/interfaces/creatures.md`, `docs/interfaces/world-streaming.md`, one showcase scenario.

The streamed plan reads the same roster and `satisfiesRules`, so streamed targets, counts and pins move too; list them. Non-goals: streamed-only rules, the streamed re-roll (`streamed-creature-habitat-gaps`), terrain, swimming or climbing movement, density limits, new species.

Pins a roster edit can move: CreatureDefenses, CreaturePathfinding, StreamedRunReplay, CaveRun phased replays, SnapshotDigestPinTests cave pins, BiomeRegistryTests, CreatureRelationsSaveTests, SanctuarySaveFixtureTests, StreamedCreatureSpawnPlanTests, territory scenario values, streamed scenario fingerprints. Run the phased pins with `NOIRPX_SLOW_TESTS=1` (`--quick` skips them). A new app-playable scenario also goes in the catalog list in `GameModelSandboxTests`.

## Acceptance
- Over seeds 42 and 1-8, every roster row places at least once, except exactly bounder level 1 and skitter level 2 (`CreatureRosterBreadthTests.caveRunRowGaps`). No committed test samples those nine seeds: measure them once and record the counts. `testCaveRunsPlaceABroadRosterAtEveryLevel` prints the rows its five daily seeds leave empty.
- If slimeskimmer still finds no site on level 4 or 6, or crystalstalker none on level 5 or 8, the pass ends blocked with the site counts; it edits no terrain and removes no further row.
- A unit test accepts a floor site with slime 2 cells away and rejects 3 cells away, a slime floor cell, and no slime.
- `testLevelOneAddsOnlyHarmlessCreaturesToMain` passes unchanged.
- Every level still places at least four species, and no two levels share a set.
- `testSlimeskimmerAndBandSevenCrystalstalkerCannotSpawnOnGeneratedTerrain` is replaced, and the streamed gap list holds the measured result.
- Attackers per level before and after, and all moved pins, are listed; same-seed replays match.
- A showcase shows a slimeskimmer beside slime in generated terrain.
