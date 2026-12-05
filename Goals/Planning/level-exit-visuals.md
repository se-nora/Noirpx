---
id: level-exit-visuals
title: The level exit is visible in the world
status: planning
priority: 45
track: noita
depends: [level-complete-transition-wiring]
blocked-by: []
areas: [rendering, renderer]
---

## Why

PLAN.md pillar 4 (descent and run structure). A level ends at the bottom band of
the cave, but only a HUD distance readout says so; nothing in the world marks
the exit.

## Scope

- Draw the exit band in the world with original art, from the value the core
  publishes. No worldgen change.
- `world-continuous-descent` replaces level transitions; drop this idea if that
  lands first.

## Acceptance

- A draft for the refinement pass: a Release screenshot near the bottom of a
  level shows the exit marking.

## Result

Written at delivery.
