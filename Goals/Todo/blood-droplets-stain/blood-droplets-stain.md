---
id: blood-droplets-stain
title: Blood droplets fly and stain what they hit
status: todo
priority: 38
complexity: 2
epic: materials
depends: [creature-death-droplets, terrain-fluid-stains]
blocked-by: []
areas: [sim-rules]
runner: claude
group: blood-droplets-stain
refinement-costs: 2.49
refinement-costs-general-purpose: 2.35
refinement-costs-manager: 0.14
---

## Why

Owner rule (2026-12-29): particles are welcome, but each one must have a purpose and an effect in the world.
A death already spills real `deathFluid` cells (`CreatureRemains`), but the specks that seem to fly
from the body exist only on screen and mark nothing. Serves PLAN.md pillars 1 and 6.

## Scope

The parent of two independent goals:
- `creature-death-droplets`: part of the spilled fluid flies as real droplets; the draw-only blood
  specks go.
- `terrain-fluid-stains`: flying blood, oil and slime mark the terrain they hit.

What is left here once both have merged is the combined result: the showcase, one end-to-end test and
any tuning the two need together (droplet speed, stain strength), within the rules those goals fix.

Out of scope: coating the player and creatures (material-stains-and-coatings).

## Acceptance

- A seeded test: a creature killed beside a wall stains at least one wall cell and one floor cell, and
  same-seed replay is identical.
- An emberwing's death leaves oil stains, a slimeskimmer's slime stains.
- A run saved with droplets in flight and stains on terrain ends in the same state as the
  uninterrupted run.
- Showcase: a kill beside a wall leaves visible stains, then water washes some of them off; its MP4
  path is part of the QA evidence.

## Result
