---
id: streamed-creature-pathing
title: Streamed ground chasers follow paths
status: todo
priority: 50
complexity: 7
track: noita
depends: [creature-pathing-generated-caves, streamed-creature-cap-benchmark]
blocked-by: []
areas: [creature-ai, entities, streaming, ai]
runner: claude
refinement-costs: 1.74
refinement-costs-architect: 0.57
refinement-costs-manager: 0.97
refinement-costs-po: 0.20
---

## Why
In the streamed world, ground creatures do not search for a path, so they stall
at bumps and ledges instead of reaching the player. Serves PLAN.md pillar 3
(Hostile caves).

## Scope
- First read `## Result` of `creature-pathing-generated-caves`. If it shipped
  no search and move function that can be reused outside `CaveRun`, do not
  implement: end BLOCKED with what it shipped instead.
- Ground walkers in the chase state, in streamed runs, use that search and move
  function (no second follower) over a window that moves with the simulated
  region. `CreaturePathing` covers one fixed rectangle today. No path uses a
  non-resident chunk.
- Record on unchanged code the seeded streamed cases where chasers stall today.
- Update the chase part of PLAN.md and `docs/interfaces/world-streaming.md`.
  Territorial patrol and defense stay steering only.
- A time-boxed showcase scenario.
- Non-goals: patrol and waypoint placement (`territorial-patrol-real-terrain`),
  flyers, burrowers, casters, saving path state, Cave Run changes.

## Acceptance
- On the recorded cases, more streamed chasers reach the attack state within a
  stated tick count than before, and none that reached it before fails.
- When the window moves during a search, the search restarts or continues by a
  documented rule, and a test shows it.
- Two runs with equal seed and inputs give equal per-tick digests, with one
  worker and with several.
- Total search stays within `Pathfinder.defaultMaxSearchNodesPerTick` with 162
  creatures; the cap benchmark is reported before and after.
- Path state is folded into the streamed digest, or shown to be fully
  determined by hashed state.
- Cave Run goldens do not change; moved streamed goldens and fingerprints are
  listed. The test that pins "no path search" is changed for chase only.
- The showcase shows a chaser that stalled before now reaching the player.
