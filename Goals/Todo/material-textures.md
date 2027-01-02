---
id: material-textures
title: Every material has a texture of its own
status: todo
priority: 35
complexity: 6
epic: graphics
depends: [material-texture-spike]
blocked-by: []
areas: [rendering]
runner: claude
---

## Why

PLAN.md pillar 6 (readable, atmospheric presentation). Every material shows the same random speckle in its own
colour, so rock, wood, ice and gold have no structure, and crystal looks like gold. `material-texture-spike` compares
the treatments; the project owner picks one. The spike's delivery adds `nora-decision-material-textures` to
`blocked-by` and the question as a `## Blocked` section.

## Scope

- Build the chosen treatment. "Keep as is" drops this goal, except that crystal still needs colours of its own.
- The pattern is part of each material's row in `MaterialPresentation`, so a new material fails the build until it has
  one.
- Every path that draws cells shows the same texture.
- Out of scope: liquids, gases, fire, heat and phase tint (`material-visual-states`), lighting, simulation.

## Acceptance

- Every solid and powder material shows its own pattern, and crystal and gold no longer share a palette.
- The same cell has the same colour on every render path, also across chunk borders; drawing a snapshot twice gives
  identical bytes and leaves the digest unchanged.
- A capture gallery shows every solid and powder material, at the default zoom.
- The cost of the material pass is measured before and after and stated in `## Result`.
