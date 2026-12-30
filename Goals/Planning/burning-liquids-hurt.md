---
id: burning-liquids-hurt
title: Burning oil and pitch hurt whoever touches them
status: planning
priority: 46
track: noita
depends: [wet-fire-interaction]
blocked-by: []
areas: [sim-rules, entities]
runner: claude
---

## Why

Burning oil and pitch look dangerous and are not. The Cave Run player takes
contact damage only from `.fire`, `.lava` and `.acid` cells
(`PlayerVitals.hazardCellCounts`), and creatures likewise, while a burning oil or
pitch cell keeps its own material. The delivered goal `player-health` listed
damage from burning oil, and `PlayerOverlay` draws hazard marks for burning oil
and pitch. Only the old Beacon Run treats them as harmful.

## Scope

Rough idea: contact with a burning liquid or fuel hurts and ignites the player and
creatures, honoring fire immunity. It changes the danger of every cave with oil or
pitch. `wet-fire-interaction` rewrites the same contact rules, so it goes first.

## Acceptance

- [ ] To be specified at refinement.
