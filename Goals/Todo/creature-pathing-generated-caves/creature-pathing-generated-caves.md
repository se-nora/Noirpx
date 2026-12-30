---
id: creature-pathing-generated-caves
title: Ground chasers reach the player across uneven cave floors
status: todo
priority: 45
complexity: 8
epic: creatures
depends: [creature-chase-cave-measurement, creature-pathfinding-waypoints]
blocked-by: []
areas: [entities, persistence-core, creature-ai]
group: creature-pathing-generated-caves
runner: claude
refinement-costs: 7.61
refinement-costs-architect: 2.52
refinement-costs-manager: 4.69
refinement-costs-po: 0.40
---

## Why
In Cave Run, a chasing crawler, basher or scuttler stalls at bumps and ledges
of the generated floor and never reaches the player, which weakens the
"Hostile caves" pillar. The pathfinder and the walker that follows it disagree
about what is walkable: the search moves between 8-cell tiles with no notion of
floor or gravity, while the walker can only walk or hop one row and refuses a
path with a waypoint more than 12 cells above or below its start.

## Scope
- First read `## Result` of `creature-chase-cave-measurement`. If it says a
  stop rule triggered, do not implement: end BLOCKED with its figures, so the
  project owner drops this goal or sends it back to refinement.
- Expected fix: a cell-level ground search whose edges are the walker's own
  moves, through one move function shared by search and walker and independent
  of `CaveRun` (streamed chasing can reuse it later). If the measurement shows
  another cause dominates, fix that one and say why in `## Result`.
- Hop and drop height: the H the measurement records. Every move lands on a
  supported cell; taller than one row only when H says so.
- Liquid keeps its higher cost in the new search; `creature-chase-moving-target`
  tests it afterwards.
- The ranged caster's use of `pathMove` keeps its one-row hop.
- Fix the fallback walking into acid, fire or lava on solid floor after the
  path move refused it.
- Integer arithmetic only, no random draws. No save layout change, but the save
  rules version goes up, so older Cave Run saves are refused as with earlier
  rule changes.
- A time-boxed showcase scenario.
- Update the chase-path decision in PLAN.md and
  `docs/interfaces/cave-world-and-cave-run.md` and `save-format.md`.
- Non-goals: walking-player or liquid-detour tests
  (`creature-chase-moving-target`), streamed chasing or patrol
  (`streamed-creature-pathing`), logic-row speedup (`cave-run-logic-cost`), a
  multi-tick airborne jump or fall state, other movement modes, saving path
  state.

## Acceptance
- On the measurement's cases, more chasers reach the attack state than before,
  and no case that reached it before fails now.
- At least 90% of the cases solvable at the recorded H reach attack within the
  measurement's tick limit, with a still player and identical start pairs.
  The case set and H are the measurement's; this goal cannot narrow them.
- On unchanged terrain, every step of a found path is a move the walker can
  legally make (tested).
- A unit test shows the path move refuses a hazard cell, and on the
  measurement's cases hazard deaths and hazard entries with pathing on are no
  higher than with pathing off.
- Per-tick pathing cost before and after is reported (local Mac figures), the
  search stays within its per-tick node cap, and p95 is no worse than before or
  the increase is stated and justified.
- `testPlayerAboveDoesNotCausePacing` and `testFlatChaseMatchesPathingOff` pass
  unmodified.
- The pathing-off golden `0xa3425633f58d0bb8`, the three streamed goldens and
  `hexmage-volley` do not change. Any other golden, fingerprint or recorded
  position list that moves is re-recorded on purpose and named in `## Result`.
- No new test takes over 3s; a slower full measurement stays in the slow tier
  beside a fast focused test.
- A showcase scenario shows a chaser that stalled before now reaching attack;
  its MP4 path is part of the QA evidence, and QA looks at frames of a hop or
  drop to check it does not read as teleporting.
