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

## Result

Every creature is an animated jointed figure at 4 pixels per cell, drawn from the
joints that `RenderCreature` carries. `CreatureFigureLayer` makes the pictures for
Metal, `FixturePixels` and the captures; the witch shares its canvas and figure
code. `CreatureSpriteAtlas` and `CreaturePass` are gone. `creature-windup-cue` is
delivered in the same merge.

- Tests: Metal and CPU agree within 2/255 for every kind; no two kinds share an
  idle silhouette; witch pictures and simulation digests are unchanged. The only
  changed scenario fingerprint is `creature-species-gallery`.
- Showcase: all kinds walking and attacking,
  `.goal/showcase/creature-species-gallery.mp4`.
- Limits: a large worm's jaw reaches 2 body pixels into the floor, and creatures
  are hard to see in dark places (`creature-dark-readability-spike`).
- Speed: a frame with 162 creatures took a CPU p95 of 12.38, 8.27 and 7.03 ms in
  three runs on a Mac 40 to 70% idle, against the 16.67 ms frame budget. On a
  fully loaded Mac an earlier version took 12.29 to 17.56 ms in seven runs, one
  over budget (`creature-figure-draw-cost`). No iPhone was measured.
- Unverified: deaths, movement easing and frozen creatures seen in the live
  app (tests cover them), and any physical iPhone.
