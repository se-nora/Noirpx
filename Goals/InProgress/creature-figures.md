---
id: creature-figures
title: Draw every creature as an animated jointed figure
status: inprogress
priority: 10
complexity: 8
epic: creatures
depends: [creature-anatomy]
blocked-by: []
areas: [rendering, renderer, entities]
runner: claude
group: creature-bodies
---

## Why

Creatures are near-solid coloured rectangles, so kinds of the same size differ only by colour and nothing moves. Absorbs `creature-body-silhouettes`.

## Scope

Rules, numbers and the project owner's decisions are in the parent goal `creature-bodies`; all numbers there are first values.

- Move the capsule, polygon and outline drawing out of `WitchRasterizer.swift` into a shared canvas, and the occlusion and
  lighting out of `WitchLayer.swift` into a shared figure layer. The witch must stay byte-identical.
- `RenderCreature` carries joints, blended in `EntityInterpolation`. Figures use 4 pixels per cell. Visible figures share
  one atlas and one instanced draw; worms are drawn in pieces.
- Metal and CPU paths both change. Delete `CreatureSpriteAtlas` and the creature part of `CreaturePass`; pickups stay.
- Keep the palette colours, white hit flash and hazard readability. Frozen creatures get an ice tint.

## Acceptance

- Drawing: Metal and CPU agree within 2/255; witch pictures and simulation digests unchanged by goals 1 and 2.
- No two kinds have the same idle figure on screen.
- Showcase: all kinds walking and attacking (extends `CreatureSpeciesGallery`); frames opened, MP4 path in the QA evidence.
- PLAN.md and the affected files in `docs/interfaces/` describe the new state.
