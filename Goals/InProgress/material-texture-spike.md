---
id: material-texture-spike
title: Choose how each material's texture looks
status: inprogress
priority: 5
complexity: 5
epic: graphics
depends: []
blocked-by: []
areas: [rendering]
runner: claude
---

## Why

PLAN.md pillar 6 asks for per-pixel material texture. Today `FixturePixels.cellColor` picks one of four close shades
per cell from a position hash, the same way for every material. Rock, sand, ice, wood and gold all show the same
speckle and differ only in colour; none has a structure of its own. Crystal draws with gold's palette
(`MaterialPresentation.goldPalette`). How strong the textures should be is the project owner's choice, made by looking.

## Scope

- A pattern for each solid and powder material that says what it is, for example strata in sandstone, cracks in
  volcanic rock, grain along wood, veins in gold, facets in crystal, grains in sand.
- Compare these treatments; no shipping value changes:
  1. today's look;
  2. a pattern per material, subtle;
  3. a pattern per material, strong;
  4. treatment 3, and cells at a material's edge look different from the inside.
- Treatments 2 to 4 give crystal colours of its own, near its violet overlay colour.
- Patterns are a pure function of material and world position, with integer math. `BackgroundPattern` already builds
  world-locked motif tiles: reuse its approach before writing another.
- Measure what each treatment adds to the CPU material pass. Treatment 4 reads neighbour cells, also across chunk
  borders; `cellColor` reads none today.
- Show what a world-locked pattern does to falling and sliding powder, which changes its shade as it moves, as today.
- Out of scope: liquids, gases, fire, heat and phase tint (`material-visual-states`), lighting, simulation.

## Acceptance

- `docs/comparisons/material-texture-spike/index.html` shows the four treatments on the same seed, tick and camera,
  with synced video of falling powder.
- Scenes are a gallery of every solid and powder material, a Cave Run and a streamed run, at the default zoom, lit and
  at ambient 0.15. Worlds come from the five daily seeds only.
- The page states the measured cost of each treatment, and which materials are still hard to tell apart in each.
- Labelled `overview*.png` files sit beside the page.
- `scripts/render-page.sh` (the loop skill's script) reports `PAGE OK`, and its `page.png` was looked at.
- No shipping pixel, golden or fingerprint changes.
- `Goals/Todo/material-textures.md` carries the question: its `blocked-by` becomes
  `[nora-decision-material-textures]`, and a `## Blocked` section lists the choices as numbered on the page.
- `## Result` names the page, states what was not verified, recommends a treatment, and ends with one plain-words
  question, including "keep as is".

## Result
