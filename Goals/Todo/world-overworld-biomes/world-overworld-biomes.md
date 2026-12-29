---
id: world-overworld-biomes
title: Give the overworld several biomes as playing fields
status: todo
priority: 48
complexity: 2
track: noita
depends: [world-surface-opening, overworld-surface-regions, overworld-surface-creatures, overworld-surface-landmarks, overworld-outer-regions]
blocked-by: []
areas: [worldgen, streaming]
runner: claude
group: world-overworld-biomes
refinement-costs: 1.83
refinement-costs-general-purpose: 1.35
refinement-costs-manager: 0.48
---

## Why

Owner direction: the overworld exists and, in the end state, provides different playing fields and biomes, as in Noita
(PLAN.md, "The overworld"). `world-surface-opening` delivers one uniform surface.

## Scope

This parent adds no feature of its own. Its sub-goals, in order:

1. `overworld-surface-regions`: the region function and three regions that differ in shape, material and hazard.
2. `overworld-surface-creatures`: creatures on the surface, a different set per region.
3. `overworld-surface-landmarks`: one landmark per region.
4. `overworld-outer-regions`: two more regions towards the world's side walls.

Rules that hold for all of them:

- A region is a range of columns. It covers the surface and the first 64 rows below it. Deeper cells belong to band 0
  and do not change. Why: going down leads into the known descent wherever one starts.
- The sky and daylight are the same in every region. Why: `surface-daylight` and `world-sky-parallax-stack` define one
  day look, and regions already differ in shape, colour and danger.
- Names, shapes and creatures are original.

What is left for this goal: check the finished surface as a whole and bring PLAN.md, "The overworld", up to date.

## Acceptance

- [ ] All four sub-goals are merged.
- [ ] On the five daily seeds (`DailyWorld.seeds`), a test walks the columns from one side wall to the other and meets
  every region, each with its own ground material, its hazard, its landmark and at least one planned creature.
- [ ] Stills of all five regions, taken in the running app's streamed run, are opened and described. Each can be told
  apart without reading the HUD.
- [ ] PLAN.md and `docs/interfaces/world-streaming.md` describe the overworld as built.

## Result
