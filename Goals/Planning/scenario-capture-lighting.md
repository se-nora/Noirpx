---
id: scenario-capture-lighting
title: Light scenario capture videos with the frame's transient light sources
status: planning
priority: 30
track: noita
depends: [light-material-tint]
blocked-by: []
areas: [tooling]
---

## Why

`ScenarioRender.litCells` lights showcase MP4s with `FixturePixels.lightMap`,
whose sources are the emissive materials and the player light only
(`LightingPass.fixtureLightSources`). The app also lights spells, explosions,
creatures, debris and blood, so a scenario whose interaction is lit by one of
those shows it darker in the video than in the game.

## Scope

- Light each `ScenarioRender` frame with the same light sources the app
  collects for a render frame.
- Use the existing `GamePresentation` light map; add no second lighting
  formula. The video ambient level (`ScenarioRender.ambientLevel`) stays.
- Out of scope: simulation rules, the lighting model, Metal rendering in the
  capture tool, the HUD, and the `--ref` capture modes.

Open question:

- How long does a render of the longest scenario take with the additional
  sources on the CPU light map?

## Acceptance

To be written by the refinement pass.

## Result

Written at delivery.
