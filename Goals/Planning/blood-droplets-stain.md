---
id: blood-droplets-stain
title: Blood droplets fly and stain what they hit
status: planning
priority: 38
complexity: 8
track: noita
depends: [blast-sparks-ignite]
blocked-by: []
areas: [sim-rules, entities, persistence-core, rendering]
runner: claude
---

## Why

Owner rule (2026-12-29): particles are welcome, but each one must have a purpose and an effect in the world.
A death already spills real `deathFluid` cells (`CreatureRemains`), but the specks that seem to fly
from the body exist only on screen, are redrawn without moving, and mark nothing. Serves PLAN.md
pillars 1 and 6.

## Scope

- A death throws some of the `deathFluid` cells it already spills as droplets in simulation state.
  The total fluid per death does not grow. The fluid is the species' own (blood, oil, slime).
- Preferred carrier: debris particles with a new `DebrisOrigin` and their own cap, so flight, rest,
  conservation, saving and drawing are reused. `MaterialThrow` does not fit: it lifts only water,
  oil or sand.
- A droplet that hits terrain leaves a persistent stain on the cells it touches. The stain changes
  how the cell looks, not its material.
- Trigger on the death itself, not on `diedThisTick`, which may stay true
  (creature-died-flag-one-tick).
- Refinement decides how a terrain stain is stored, saved, digested, drawn and washed off, what
  happens to it when its cell moves or is destroyed, and its memory cost per chunk.
- Remove the draw-only death-blood emitter. If no emitter kind is left, delete
  `RenderParticleEmitter`, the emitter half of `ParticlePass` and their tests and docs.
- Out of scope: coating the player and creatures (material-stains-and-coatings).

## Acceptance

- A seeded test: a death beside a wall stains wall and floor cells, and same-seed replay is identical.
- Fluid cells in the grid plus droplets in flight equal the count the death spilled, until another
  rule consumes them.
- An oil-bleeding species throws oil, not blood.
- A run saved and restored with droplets in flight and stains on terrain ends in the same state as
  the uninterrupted run.
- Water removes a stain as fixed by refinement.
- Caps hold with many deaths in one tick; the benchmark stays within the budget fixed by refinement.
- Showcase: a kill beside a wall leaves visible stains; its MP4 path is part of the QA evidence.

## Result
