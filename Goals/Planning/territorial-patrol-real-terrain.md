---
id: territorial-patrol-real-terrain
title: Make territory patrol visible and arriving on real streamed terrain
status: planning
priority: 40
complexity: 5
track: gameplay
depends: []
blocked-by: []
areas: [creature-ai]
runner: claude
---

## Why

`territorial-patrol` delivers ground-walker patrol inside `.wander`, but on
real streamed terrain the pinned integration run records 0 arrivals and 52
blocked skips: waypoints are rarely reachable along the member's own row, so
members mostly cycle through blocked waypoints. Its showcase scenario
(`streamed-territory-patrol`) puts the waypoint on the default wander side, so
it cannot tell patrol from plain wander, and the visible walk is 8 cells after
120 idle ticks. Its summary string still says "instead of wandering freely".

## Scope

- Decide how a patrol waypoint becomes reachable on real terrain: waypoint
  placement on standable ground, or the path follower in streamed worlds (see
  `streamed-creature-pathing`). Record the choice and the tradeoff in PLAN.md.
- Rework the showcase so the first waypoint lies against the default wander
  direction, the walk is long enough to read on screen, and the idle lead-in is
  short; fix the summary string to match.
- Out of scope: patrol for hoppers, burrowers and flyers, and rests or
  hysteresis at the 128-cell boundary (separate goals if wanted).

## Acceptance

- A seeded streamed run shows at least one real arrival at a waypoint, pinned
  by a test.
- The showcase scenario's walk goes against the default wander direction, with
  a test that pins it.
- Cave Run fingerprints and the streamed golden digest move only where the
  change is intended, and `## Result` lists which.
