---
id: scenario-capture-lighting
title: Apply the lighting pass to scenario capture videos
status: planning
priority: 30
track: noita
depends: [light-material-tint]
blocked-by: []
areas: [tooling]
---

## Why

`CaptureComparison --scenario` renders showcase MP4s through `ScenarioRender`,
which rasterizes the cells and the caption but never applies the lighting pass.
Lighting changes, such as light tinted by water or lava in
`light-through-liquids`, are therefore invisible in the showcase videos that
serve as QA evidence.

## Scope

- Composite the lighting pass onto each `ScenarioRender` frame before the
  upscale and the caption, as the app does: the light sources of the render
  frame, occlusion from the simulation snapshot, and the frame's ambient level.
- Use the existing `GamePresentation` light map and composite; add no second
  lighting formula.
- Out of scope: simulation rules, the lighting model, Metal rendering in the
  capture tool, the HUD, and the `--ref` capture modes.

Open questions:

- Should every scenario be lit, or may a scenario opt out when darkness hides
  the interaction it advertises?
- How long does a lit render of the longest scenario take with the CPU light
  map?

## Acceptance

To be written by the refinement pass.

## Result

Written at delivery.
