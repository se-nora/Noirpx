---
id: headless-live-pickup-route
title: Headless route that shows a live pickup
status: planning
priority: 60
track: tooling
depends: []
blocked-by: []
areas: [tooling]
runner: claude
---

## Why

No route in `scripts/headless-states/` produces a drop, so visual checks cannot
judge pickups in the running app. The pickup-save-state delivery resumed a run
that held none, and recorded its visual check UNVERIFIED for that reason.

## Scope

A deterministic route (seed plus scripted input) that ends with an uncollected
pickup on screen, listed in `docs/game-states.md`. No change to simulation
rules or loot tables.

## Acceptance

- `scripts/noirpx-headless goto` reaches the new state and its PNG shows at
  least one live pickup.
- Saving in that state and resuming through Continue shows the same pickup in
  the same place, with before and after captures.
