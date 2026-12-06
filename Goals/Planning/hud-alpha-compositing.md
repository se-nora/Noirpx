---
id: hud-alpha-compositing
title: Make translucent HUD fills blend instead of drawing opaque
status: planning
priority: 3
track: feature
depends: []
blocked-by: []
areas: [renderer, ui]
---

## Why

HUD fills that ask for alpha below 255 draw opaque in the app. Found during
sandbox-in-app-mode: `DisplayListRaster.overlay` / `drawFillRect` write
alpha 255 into the transparent HUD canvas for such fills, although the
compositing shader blends correctly. So the pause overlay backdrop
(`HUDLayout.swift:29`, alpha 160) is opaque instead of dimming the game, and
any other translucent HUD fill (wand pill, loading panel) is likely affected.
Release captures of sandbox playback showed a black alpha-160 fill as pure
black over bright lava.

## Scope

Confirm with Release captures which HUD fills are affected, then make the HUD
raster keep the fill's alpha (premultiplied or straight, matching the
compositing shader) so translucent fills blend over the world. Check headless
renders (CaptureComparison, HUDRender) use the same raster and stay
consistent. Decide per component whether opaque was relied on (for example
the sandbox playback panel is deliberately opaque now).

## Acceptance

To be written at refinement.

## Result
