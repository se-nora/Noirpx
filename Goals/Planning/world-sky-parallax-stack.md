---
id: world-sky-parallax-stack
title: Layered parallax sky above the surface
status: planning
priority: 31
complexity: 7
track: noita
depends: [world-background-rendering, world-surface-opening]
blocked-by: []
areas: [rendering]
runner: claude
---

## Why

Above ground the background is distant scenery: a sky with mountains,
hills and clouds that scroll slower than the camera to give depth, as in
Noita. The underground biome background is world-locked; the sky stack is
its above-ground counterpart and needs the surface region from
`world-surface-opening`.

## Scope

- Background layers behind the surface's open air, back to front: a
  gradient sky with a sun or moon disc, at least 3 mountain or hill
  layers, and 1 or 2 cloud layers.
- Each layer has `parallaxX`, `parallaxY`, `horizonOffset`, `tint`,
  `opacity` and `atmosphericFade`; far layers move less than near ones.
- The layers are lit only by the ambient light and the directional (sun)
  light, never by point lights; night lowers the ambient and darkens them.
- Out of scope: weather, animated clouds beyond parallax drift, the
  underground background.

## Acceptance

- Moving the camera by D cells moves each layer by D x `parallaxX` within
  1 pixel, far layers less than near ones.
- A point light next to the sky changes no sky pixel.
- A night ambient darkens every layer against the day ambient.
- The render cost is measured with the sky stack split from the rest of
  the frame, against the cost without it.
- A visual check in the headless streamed run on the surface and a showcase
  scenario with the camera panning over the sky.

## Result
