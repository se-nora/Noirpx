---
id: sanctuary-route-load-flake
title: The sanctuary headless route reaches the sanctuary on a busy machine
status: planning
priority: 30
track: tooling
depends: []
blocked-by: []
areas: [app-host]
---

## Why

`HeadlessStateRouteTests.testEveryRouteReachesItsScreen` failed once during the
`light-material-tint` delivery (2026-12-11, machine load average near 19): the
`sanctuary` route ended on `died`, not `playing`. The same test-host build
passed the route test run on its own minutes later. A delivery gate that fails
with machine load costs a whole checks run each time.

It failed the same way in the `renderer-frame-resource-ring` delivery
(2026-12-12); the route alone then reached the sanctuary on that branch and on
`main`, at load average 10 to 13.

## Scope

Find why the character dies when the machine is busy, then make the route
independent of load. Unproven lead: `GameModel.digToExit` schedules its erase
batches 30 ticks past the last published bundle; a worker further ahead than
that gets them all on one tick, where they are truncated, so the shaft is
incomplete and the character lands.

## Acceptance

1. The cause is reproduced on demand (a test or a documented command that makes
   the route die), not inferred from one failure.
2. With that reproduction in place, the route reaches the sanctuary.
