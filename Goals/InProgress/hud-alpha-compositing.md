---
id: hud-alpha-compositing
title: Translucent HUD fills blend over the world instead of drawing opaque
status: inprogress
priority: 11
complexity: 5
track: feature
depends: []
blocked-by: []
areas: [renderer, ui, hud]
runner: claude
---

## Why

HUD fills that ask for alpha below 255 draw opaque in the app. The HUD is
rasterized onto a transparent canvas (`DisplayListRaster.overlay`) and blended
over the world by HUD alpha (`mix(base, hud.rgb, hud.a)` in the Metal fragment
shader, `HeadlessHUD.composite` on the CPU). `drawFillRect` and `drawPixel` in
`Sources/GamePresentation/DisplayListRaster.swift` write alpha 255 for every
pixel they touch and add the source colour to the destination without
weighting it by the source alpha. So the pause backdrop (`HUDLayout.swift`,
black at alpha 160) is solid black instead of dimming the game, and every
other translucent fill is affected the same way: panels at alpha 220, 160 and
140 in `HUDLayout.swift`, the slot dialogs, wand edit and crafting panels,
`InGameComponents.swift`, the loading screen, the world map overlay.
`docs/interfaces/hud.md` documents the defect as the reason the sandbox
playback panel is opaque.

A pause menu that blacks out the run hides the state the player paused to
look at (PLAN.md pillar 6, readable presentation).

## Scope

- `DisplayListRaster`: fills, round rects, strokes, text and swatch pixels
  composite with straight (non-premultiplied) source-over on the RGBA canvas:
  `outA = a + dstA * (255 - a) / 255`, colour weighted by the two alphas and
  divided by `outA`. Straight alpha is what the shader's `mix` and
  `HeadlessHUD.composite` expect, so neither of them changes.
  - On the transparent canvas a single translucent fill keeps its colour and
    its alpha.
  - On an opaque destination the result is the usual
    `(src * a + dst * (255 - a)) / 255` and stays opaque, with the rounding
    `HeadlessHUD.composite` uses.
- Paths that present the raster as an opaque base image keep doing so
  explicitly: `MetalRenderer.drawLoadingScreen` and `drawHUDOnly`, and the
  loading entry in `Sources/HUDRender/UICatalog.swift`. They composite the
  list over opaque black (`DisplayListRaster.rasterize` or equivalent), so a
  translucent loading panel never shows undefined texture content.
- Review every colour with alpha below 255 in `Sources/GamePresentation`
  (grep `rgba(` with a fourth component under 255, plus `panelBg` and
  `pillBg` in `DisplayList.swift`): each one either blends as its author
  intended or is set to alpha 255 because legibility needs an opaque panel.
  The sandbox playback panel stays opaque (its colours are alpha 255).
- `docs/interfaces/hud.md`: the Raster paragraph and the sandbox playback
  panel paragraph describe the blending raster.
- `UICatalog` gains no entry (no new screen or state); its pictures change
  where translucent fills overlap other HUD items.

Non-goals: HUD layout, new components, the shader, lighting of the HUD (it
stays unlit), premultiplied textures.

## Acceptance

- Unit tests (`Tests/GamePresentationTests`), named for intent:
  - a black alpha-160 fill on the transparent canvas yields (0,0,0,160);
  - the same fill over an opaque (200,100,50,255) destination yields the
    exact source-over bytes with alpha 255;
  - two stacked translucent fills yield the straight-alpha result of the
    formula above;
  - an alpha-255 fill and text glyphs are byte-identical to today;
  - `HeadlessHUD.composite` of the pause overlay state over a uniform bright
    frame leaves backdrop pixels strictly between black and the frame colour
    (dimmed, not black), and panel text pixels unchanged.
- Loading screen: the raster presented by `drawLoadingScreen` has alpha 255
  everywhere (unit test on the function that builds its pixels).
- `HUDRender --catalog <dir>` pictures before and after are attached in the QA
  evidence; every changed picture is explained by a translucent fill.
- Runtime evidence on both entry paths: a Release headless capture
  (`CaptureComparison` or `HUDRender`) and a screenshot of the launched macOS
  app, both of the pause overlay over a bright scene (lava), show the world
  dimmed behind the backdrop.
- Showcase: no sandbox scenario fits, because playback draws only the opaque
  playback panel and cannot open the pause overlay; `## Result` says so and
  the UI catalog pictures are the visual evidence.
- `scripts/checks.sh --full` passes.

## Result

Written at delivery.
