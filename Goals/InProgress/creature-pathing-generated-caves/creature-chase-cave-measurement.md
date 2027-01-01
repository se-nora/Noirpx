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

## Result

Delivers a measurement only; game behavior is unchanged. It finds H = 3 and
triggers stop rule 2, so `creature-pathing-generated-caves` goes back to
refinement. The full merge check runs the slow tier, so this measurement adds
about 650 CPU seconds to it until the test is removed; the parent's refinement
can decide when.

Short chain: complexity 4, no hard area (tests-only measurement).

QA skipped: tests only, area creature-ai is not visual, no host or rendering
paths, and the reviewer's approval with the quick checks covers every criterion.

Measured by `CreatureChaseCaveMeasurementTests` (tests only). Seeds
14505432815329699679, 3138801551587130558 and 163260110112843665 (the first
three of `DailyWorld.seeds` for the UTC day 2027-01-01), levels 1-3, crawler, basher and scuttler, a still player,
pacifist run settled for 120 ticks, tick limit 3600: 162 cases. Two runs on
these seeds wrote byte-identical tables. Another day uses other seeds and gives
other figures.

Walkers barely connect generated terrain: only 46 of 162 cases have any route
at hop and drop height 4, and pathing on reaches attack in 36 (off: 26).

- **Largest cause of stalling:** a refused move (neither the walk nor a
  one-row hop is legal) and the pause that follows it: 47586 of 77954 ticks
  stood in the fallback (61.0%), and all 7614 stood ticks of the solvable cases
  that failed. Next is the route rejected by the 12-row vertical rule (28466,
  36.5%); no route within the search cost is 2.3%, the unfinished capped
  search 0.1%. Behind the refused moves: an unsolvable case reaches a median of
  only 6 footings spanning 0 rows, and `canStand` needs a blocking cell under
  the whole body width. A temporary probe during development (not committed,
  one level-1 cave, 42 pairs) solved 8 at height 4 with that rule, 17 when one
  supported column was enough, and no more when hops were also allowed where
  the walk is legal. This suggests the footing rule limits reach more than the
  hop height does.
- **H = 3** (42 of the 46 cases solvable at 4, 91.3%; H = 2 solves 37, 80.4%).
  The margin is one case. A wider development sample on the same seeds (5, 1
  and 1 pairs per rise bucket, not committed) gave H = 2 (56 of 62).
- **Unsolvable at 4: 116 of 162.** No case with a foot-row difference of 9 or
  more is solvable at any height.
- **Stop rule 1** (under 10% of solvable cases fail with pathing on, parent not
  worth doing): 11 of 46 fail, 23.9%. Does not trigger.
- **Stop rule 2** (over half of the failing cases unsolvable at 4, parent goes
  back to refinement): 115 of 126, 91.3%. **Triggers.** Counting the scan
  picks with no opening to the player changes nothing (91.3%).

No showcase scenario: tests only.

### Case counts

| case counts: seed | level | crawler | basher | scuttler |
| --- | --- | --- | --- | --- |
| 14505432815329699679 | 1 | 6 | 6 | 6 |
| 14505432815329699679 | 2 | 6 | 6 | 6 |
| 14505432815329699679 | 3 | 6 | 6 | 6 |
| 3138801551587130558 | 1 | 6 | 6 | 6 |
| 3138801551587130558 | 2 | 6 | 6 | 6 |
| 3138801551587130558 | 3 | 6 | 6 | 6 |
| 163260110112843665 | 1 | 6 | 6 | 6 |
| 163260110112843665 | 2 | 6 | 6 | 6 |
| 163260110112843665 | 3 | 6 | 6 | 6 |

The scan takes player spots every 16 columns and, per spot and rise bucket, one
creature footing within detection radius picked by a hash. Each seed, level and
kind then keeps 4 pairs with a rise of 0-8 rows, 1 of 9-15 and 1 of 16 or more,
evenly spaced. Near pairs are therefore weighted: the "all" rows are not a
uniform sample, and the weighting makes stop rule 2 harder to trigger.
Creature starts are arbitrary safe footings, often tiny ledges, not the game's
spawn positions, so "unsolvable" is not a share of real spawns.

### Solvability

Flood fill over footings with the walker's moves: walk where legal, otherwise
hop or drop to the nearest column within the body width. `H=n` allows hops and
drops of n rows. The test's move copy matched `advanceAlongPath` at height 1 in
5340 comparisons, 0 disagreements.

| solvable at hop and drop H | cases | H=1 | H=2 | H=3 | H=4 |
| --- | --- | --- | --- | --- | --- |
| seed 14505432815329699679 | 54 | 11 | 13 | 14 | 14 |
| seed 3138801551587130558 | 54 | 12 | 12 | 14 | 17 |
| seed 163260110112843665 | 54 | 12 | 12 | 14 | 15 |
| level 1 | 54 | 11 | 11 | 11 | 12 |
| level 2 | 54 | 8 | 8 | 11 | 14 |
| level 3 | 54 | 16 | 18 | 20 | 20 |
| crawler | 54 | 13 | 14 | 15 | 16 |
| basher | 54 | 9 | 10 | 11 | 12 |
| scuttler | 54 | 13 | 13 | 16 | 18 |
| rise 0-8 | 108 | 35 | 37 | 42 | 46 |
| rise 9-15 | 27 | 0 | 0 | 0 | 0 |
| rise 16+ | 27 | 0 | 0 | 0 | 0 |
| all | 162 | 35 | 37 | 42 | 46 |

| solvable cases by hop (row) and drop (column) | drop 0 | drop 1 | drop 2 | drop 3 | drop 4 |
| --- | --- | --- | --- | --- | --- |
| hop 1 | 33 | 35 | 37 | 39 | 39 |
| hop 2 | 33 | 35 | 37 | 39 | 39 |
| hop 3 | 36 | 38 | 40 | 42 | 42 |
| hop 4 | 40 | 42 | 44 | 46 | 46 |

Of the cases solvable at H, these need a drop (hops up to H without drops do
not solve them): 2 at H=1, 4 at H=2, 6 at H=3 and at H=4. Unsolvable cases at
4: footings reached median 6, maximum 41; rows spanned median 0, maximum 4.

Scan picks left out because no body-sized opening leads to the player:

| kind | picks with no opening | share |
| --- | --- | --- |
| crawler | 1 of 305 | 0.3% |
| basher | 0 of 249 | 0.0% |
| scuttler | 2 of 382 | 0.5% |

### Chase, pathing on and off

"Path share" is the share of chase move ticks moved by a path. "Other deaths"
are lost footing (health left). The longest shortest route takes 112 ticks, but
the latest attack came on tick 2608, so a longer limit might add a few.

| outcome | pathing | cases | reached | reached unsolvable at 4 | hazard deaths | other deaths | hazard entries | gave up | path share of chase moves |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| crawler | on | 54 | 13 | 0 | 0 | 2 | 0 | 0 | 0.6% of 24051 |
| crawler | off | 54 | 9 | 0 | 0 | 2 | 0 | 0 | 0.0% of 26436 |
| basher | on | 54 | 10 | 1 | 0 | 3 | 0 | 0 | 0.7% of 19271 |
| basher | off | 54 | 8 | 1 | 0 | 3 | 0 | 0 | 0.0% of 20166 |
| scuttler | on | 54 | 13 | 0 | 0 | 3 | 0 | 0 | 0.5% of 35209 |
| scuttler | off | 54 | 9 | 0 | 0 | 3 | 0 | 0 | 0.0% of 38783 |
| level 1 | on | 54 | 11 | 0 | 0 | 1 | 0 | 0 | 0.5% of 27806 |
| level 1 | off | 54 | 7 | 0 | 0 | 1 | 0 | 0 | 0.0% of 30337 |
| level 2 | on | 54 | 8 | 0 | 0 | 6 | 0 | 0 | 0.5% of 26977 |
| level 2 | off | 54 | 6 | 0 | 0 | 6 | 0 | 0 | 0.0% of 28463 |
| level 3 | on | 54 | 17 | 1 | 0 | 1 | 0 | 0 | 0.7% of 23748 |
| level 3 | off | 54 | 13 | 1 | 0 | 1 | 0 | 0 | 0.0% of 26585 |
| rise 0-8 | on | 108 | 36 | 1 | 0 | 6 | 0 | 0 | 1.0% of 44257 |
| rise 0-8 | off | 108 | 26 | 1 | 0 | 6 | 0 | 0 | 0.0% of 51111 |
| rise 9-15 | on | 27 | 0 | 0 | 0 | 1 | 0 | 0 | 0.1% of 17032 |
| rise 9-15 | off | 27 | 0 | 0 | 0 | 1 | 0 | 0 | 0.0% of 17032 |
| rise 16+ | on | 27 | 0 | 0 | 0 | 1 | 0 | 0 | 0.0% of 17242 |
| rise 16+ | off | 27 | 0 | 0 | 0 | 1 | 0 | 0 | 0.0% of 17242 |
| solvable at 4 | on | 46 | 35 | 0 | 0 | 0 | 0 | 0 | 3.1% of 7857 |
| solvable at 4 | off | 46 | 25 | 0 | 0 | 0 | 0 | 0 | 0.0% of 14711 |
| all | on | 162 | 36 | 1 | 0 | 8 | 0 | 0 | 0.6% of 78531 |
| all | off | 162 | 26 | 1 | 0 | 8 | 0 | 0 | 0.0% of 85385 |

The one "reached unsolvable at 4" case reached attack although the static
snapshot has no route. The likely cause is that the world keeps changing during
a chase; this was not traced.

### Fallback causes, pathing on

On these seeds the path held at each move explains every fallback move tick (0
unexplained).

| fallback cause, pathing on | ticks all cases | stood still all | ticks failing solvable | stood still failing solvable | failing solvable cases where it stood most | failing unsolvable cases where it stood most |
| --- | --- | --- | --- | --- | --- | --- |
| same-row handover to the fallback (normal) | 0 | 0 | 0 | 0 | 0 | 0 |
| move refused: aim straight above or below | 0 | 0 | 0 | 0 | 0 | 0 |
| move refused: no legal walk or hop | 13136 | 13136 | 1944 | 1944 | 0 | 0 |
| pause after a refused move | 34463 | 34450 | 5670 | 5670 | 11 | 68 |
| no route within the search cost | 1800 | 1798 | 0 | 0 | 0 | 2 |
| route rejected by the 12-row vertical rule | 28586 | 28466 | 0 | 0 | 0 | 45 |
| route exists, capped search not finished | 104 | 104 | 0 | 0 | 0 | 0 |
| first chase tick, not asked yet | 0 | 0 | 0 | 0 | 0 | 0 |
| frozen or stunned | 0 | 0 | 0 | 0 | 0 | 0 |
| never stood in the fallback | - | - | - | - | 0 | 0 |

### Streamed regions (report only)

Gallery bands 0-2 of `StreamedWorldGenerator`, a 512 by 256 region at each band
start, same scan and flood fill: 77 of 162 cases solvable, the same at every H.

| streamed regions: seed | band | cases | H=1 | H=2 | H=3 | H=4 | no opening |
| --- | --- | --- | --- | --- | --- | --- | --- |
| 14505432815329699679 | 0 | 18 | 5 | 5 | 5 | 5 | 1 of 60 |
| 14505432815329699679 | 1 | 18 | 12 | 12 | 12 | 12 | 15 of 89 |
| 14505432815329699679 | 2 | 18 | 5 | 5 | 5 | 5 | 15 of 82 |
| 3138801551587130558 | 0 | 18 | 11 | 11 | 11 | 11 | 3 of 60 |
| 3138801551587130558 | 1 | 18 | 7 | 7 | 7 | 7 | 4 of 99 |
| 3138801551587130558 | 2 | 18 | 7 | 7 | 7 | 7 | 6 of 52 |
| 163260110112843665 | 0 | 18 | 11 | 11 | 11 | 11 | 2 of 86 |
| 163260110112843665 | 1 | 18 | 11 | 11 | 11 | 11 | 15 of 143 |
| 163260110112843665 | 2 | 18 | 8 | 8 | 8 | 8 | 11 of 106 |
| all |  | 162 | 77 | 77 | 77 | 77 |  |

### Per-tick pathing cost

`testSlowTierTimingOnGeneratedCave` (today's `DailyWorld.seed`, thread CPU time,
this Mac, release): p50 147 us, p95 951 us, max 1259 us over 200 sampled ticks,
250 nodes per tick (mean and maximum), 50 routes found, 0 unreachable.

### Not verified

- iPhone or any other device cost.
- A moving player, and terrain changing after the 120-tick snapshot.
- Hazards: 0 hazard entries and deaths in these cases does not show that the
  fallback avoids acid, fire or lava.
- Other days' seeds, and kinds other than the three ground chasers.
- Active cells were a 301 by 189 window around the player, as the camera window.

### Reproduce

`NOIRPX_WORLD_SEED` selects these three seeds; without it the current day's
caves are measured.

Each seed is its own slow test, and the last to finish writes the table of all
three. One seed takes about 200 to 230 CPU seconds on this Mac (about 2.5
minutes of wall time with the three side by side); all three in one test would
pass 600 of the 900 CPU seconds the unit test runner allows a test.

```sh
NOIRPX_WORLD_SEED=14505432815329699679 NOIRPX_SLOW_TESTS=1 NOIRPX_CHASE_TABLE="$PWD/.goal/chase.txt" python3 scripts/run-unit-tests.py --filter CreatureChaseCaveMeasurementTests -c release --scratch-path .build
```
