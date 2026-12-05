---
id: level-complete-transition-wiring
title: Reaching the shaft goal takes the player to the sanctuary and next level
status: planning
priority: 25
track: noita
depends: [render-material-color-exhaustive]
blocked-by: []
areas: [app-host, ui]
---

## Why

PLAN.md pillar 4 (descent and run structure). `CaveRun` sets `isLevelComplete`
and expects the host to call `nextLevel()`, but reading `AppleHost` shows that
nothing calls `GameModel.nextLevel()`. Finishing a level appears to do nothing in
the app, so the delivered sanctuary and later biomes seem unreachable. Not
observed in the running app.

## Scope

- Reproduce in a macOS build first.
- Wire level completion in the app to the sanctuary, and the sanctuary exit to
  the next level, using the existing run-control commands. Check whether
  `exitSanctuary` has a caller too.
- `world-continuous-descent` later replaces level transitions; keep this wiring
  small.

## Acceptance

- A draft for the refinement pass: a scripted or driven run reaches the shaft
  goal, shows the sanctuary, leaves it and starts level 2, with screenshots.

## Result

Written at delivery.
