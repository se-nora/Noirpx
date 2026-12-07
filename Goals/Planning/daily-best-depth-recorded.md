---
id: daily-best-depth-recorded
title: Record the daily run's best depth
status: planning
priority: 5
track: feature
depends: []
blocked-by: []
areas: [app-host]
---

## Why

`recordDailyBest` in `AppleHost/GameModel.swift` has no caller, so the
`noirpx.dailyBest.<date>` value the title screen shows and the save-isolation
tests guard is never written. Found during sandbox-in-app-mode.

## Scope

Decide when a daily run records its best depth (on death, on Save & Quit, on
each level exit, or the deepest of these) and wire one caller; then show it
where the title already reads it. Needs a product decision on the moment of
recording before it can move to Todo.

## Acceptance

To be written at refinement.

## Result
