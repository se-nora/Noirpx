---
id: creature-chase-cave-measurement
title: Measure why cave chasers stall and how far they must step
status: inprogress
priority: 45
complexity: 4
epic: creatures
depends: [cave-room-for-larger-witch, larger-witch-body]
blocked-by: []
areas: [creature-ai]
group: creature-pathing-generated-caves
runner: claude
---

## Why
How often ground chasers reach the player in generated Cave Run terrain, and
why they stall, is unmeasured. The fix in `creature-pathing-generated-caves`
depends on one number: how high a walker must hop or drop. It depends on the
witch-size goals so the figures describe the shipping caves and body.

## Scope
- Tests only, in one new file under `Tests/SimulationCoreTests/`; no production
  change.
- At least 3 seeds by 3 biome levels (`CaveRun(seed:width:height:level:)`),
  with crawler, basher and scuttler and a still player.
- Start pairs picked by a scan rule, not fixed coordinates, covering foot-row
  differences of 0-8, 9-15 and 16 cells or more. One fixed tick limit, long
  enough for the longest case.
- From identical starts with pathing on and off: who reaches attack, hazard
  deaths and entries, the share of chase ticks moved by a path, and a count of
  fallback causes. The normal same-row handover to the fallback is its own
  cause, and "no route" is told apart from "rejected by the vertical rule"
  (for example with a fresh uncapped `Pathfinder` in the test).
- A cell-level flood fill using the walker's exact moves at hop heights 1, 2, 3
  and 4, with drops counted separately. The test's own move copy must agree
  with `advanceAlongPath` at height 1.
- Report only: the same solvability on a few streamed-generator regions, to
  size `streamed-creature-pathing`.
- Per-tick pathing cost from `testSlowTierTimingOnGeneratedCave`.
- If the full measurement cannot run under 3s, put it in the slow tier
  (`skipUnlessSlowTier`) beside a fast focused test.
- The result feeds the parent goal, not an owner choice: no comparison page.
  Tests only, so no showcase scenario.

## Acceptance
- Case counts are reported per seed, level and species, with at least 30 cases
  overall that are solvable at some tested hop height.
- Two runs give identical tables.
- The fast test takes under 3s and no golden, fingerprint or save version
  changes.
- `## Result` records the tables, names the largest cause of stalling, and
  states:
  - H, the smallest hop height in 1..4 that solves at least 90% of the cases
    solvable at 4;
  - how many cases are unsolvable at 4 (they need airborne or bigger moves);
  - the stop rules: fewer than 10% of solvable cases failing to reach attack
    with pathing on means the parent is not worth doing; more than half of the
    failing cases being unsolvable at 4 means the parent goes back to
    refinement.
