---
id: headless-dig-to-exit-timing-independent
title: Headless dig-to-exit does not depend on fall timing
status: planning
priority: 35
track: tooling
depends: [world-streaming-run-hud-map]
blocked-by: []
areas: [tests-infra, app-host]
---

## Why

The `sanctuary` headless route digs after a wall-clock wait, and
`GameModel.digToExit` relies on refill batches, counted from the fall distance,
to outrun material pouring into the shaft. On a loaded machine it dug early in
the run and the character died, which failed a delivery gate of
`world-streaming-run-hud-map`. Fitting the count took several review rounds.
One case stays open: if the main thread stalls for 31 ticks or more between
published frames, the queued batches land on one tick. That case is the lead
of `sanctuary-route-load-flake`, so refinement should merge or close one of the
two. Left from review: drops of 2 to 20 cells are covered by analysis only, and
the refill comment in `dig-to-exit` is off by one tick ("from the first tick of
the fall" is the tick after it) and says "under the band" for rows that start
four rows inside it.

## Scope

Make the headless route reach the sanctuary by a method that needs no refill
count or tick margin derived from fall speed, without changing player-facing
simulation rules.

## Acceptance

1. A hosted test reaches the sanctuary alive for every fall height from 1 cell
   up and across a range of dig ticks, with no paint left queued.
2. `dig-to-exit` contains no refill count derived from fall distance.
3. The `sanctuary` route passes.
