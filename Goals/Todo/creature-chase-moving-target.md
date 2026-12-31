---
id: creature-chase-moving-target
title: Prove chasing a walking player and preferring dry routes
status: todo
priority: 45
complexity: 4
epic: creatures
depends: [creature-pathfinding-waypoints, creature-pathing-generated-caves]
blocked-by: []
areas: [entities, creature-ai]
runner: claude
refinement-costs: 1.83
refinement-costs-general-purpose: 1.35
refinement-costs-manager: 0.48
---

## Why

Every full-run chase test has a player who stands still. A chaser keeps an old
goal for up to 8 ticks or 16 cells, so a walking player may shake it off for no
reason. No test offers a dry and a wet route of equal length either, so nothing
guards the rule that liquid costs more. PLAN.md pillar 3 (Hostile caves).

## Scope

- Two tests on hand-built layouts, on the ground search and move function that
  `creature-pathing-generated-caves` ships, beside `CreaturePathfindingTests`:
  - A walking player. A scripted player walks away from a crawler in bursts over
    a floor with one-row bumps. The player is faster, so the script pauses often
    enough that the gap never exceeds the crawler's `loseInterestRadius`. It
    walks at least 300 ticks, makes the crawler replan early (goal moved more
    than `earlyReplanCells`) at least once, then stands still.
  - Two routes. A dry one and a flooded one join the same start and goal with
    the same number of moves. The layout is tested in both arrangements (dry
    above, dry below), so a tie-break cannot pass it by luck.
- Fix only what these tests show to be broken. A fix that changes a rule bumps
  `SaveCodec.rulesVersion` and updates the chase-path text in PLAN.md and
  `docs/interfaces/cave-world-and-cave-run.md`.
- No generated cave: equal routes are rare there, so a seed would have to be
  hand-picked, and `creature-chase-cave-measurement` already covers chasing in
  generated terrain.
- Non-goals: predicting where the player goes, jumping players, faster chasers,
  streamed runs (`streamed-creature-pathing`), new measurements.

## Acceptance

- [ ] While the player walks, the crawler never leaves `.chase` except for
      `.attack`, and every stretch without progress toward the player is at most
      `WaypointPath.abandonPauseTicks` plus two move intervals long.
- [ ] After the player stops, the crawler reaches `.attack` within twice the
      ticks its remaining moves need at its `moveInterval`.
- [ ] The test asserts that at least one early replan happened.
- [ ] In both arrangements the crawler takes the dry route and touches no liquid
      cell. With the dry route closed it takes the wet one and arrives.
- [ ] Two equal runs give the same per-tick `sessionDigest`. (Resuming a save
      mid-chase belongs to `resumed-run-keeps-creature-paths`: a save holds no
      path state until that goal.)
- [ ] `testChaseCrossesUnderWallThroughFloodedTunnel`,
      `testFlatChaseMatchesPathingOff` and `testPlayerAboveDoesNotCausePacing`
      pass unmodified. No new test takes over 3 seconds.
- [ ] If nothing needed a fix, no app source, golden or fingerprint changes, and
      `## Result` says no showcase was added because this is tests only. If a
      rule changed, a showcase scenario shows the repaired chase and `## Result`
      names every moved golden and fingerprint.
