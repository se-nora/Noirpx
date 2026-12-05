---
id: fix-title-screen-resolution
title: Render menus and HUD at a readable resolution and make the title screen usable
status: inprogress
priority: 1
complexity: 5
track: noita
depends: [main-menu-title-screen, run-loading-screen]
blocked-by: []
areas: [app-host, ui]
---

## Why

On `main` (0.191.0) the title screen is too low resolution to use (reported
by Nora with a screenshot):

- The Metal HUD/menu display list is rasterized at the simulation cell grid
  (`FixtureViewport` columns × rows, about 509 × 265 on a wide window), and
  `GameUI` shrinks it again by `rows / 450`. The result is stretched with
  nearest-neighbour sampling, so text and buttons are blocky and the button
  stack runs past the bottom of the window. Nora could not start a run.
- `BitmapFont`'s glyph table mixes two bit layouts. The rasterizer reads bits
  7..3, but most letters were stored in bits 6..1, so glyphs are clipped
  ("NOIRPX" renders as "NCIFFX").
- The logo asks for 3× text, but text items cannot carry a scale, so it is
  drawn at 1× inside a 3× rect.
- The in-game display list is sized from the world dimensions, not the
  screen, and is then squeezed into the viewport texture.
- The SwiftUI debug HUD panel (version, controls, seed, FPS) is drawn over
  the title and other menu screens.

## Scope

- A HUD canvas derived from the drawable: an integer pixel scale
  `k = max(1, drawableHeight / 450)` and a canvas of `drawable / k`. Menus and
  the in-game HUD rasterize at that canvas and the HUD texture is uploaded at
  canvas size (the shader samples by UV), so UI pixels are crisp integer
  multiples of device pixels and independent of the simulation grid.
- `DisplayListState.viewportWidth/Height` carry the HUD canvas size and
  `GameUI` sizes its display list from it.
- Hit-testing maps the click through the same placement used for drawing.
- Correct, consistent 5×7 glyph table; text runs can carry an integer scale
  (used by the title logo).
- The SwiftUI debug HUD panel and iOS touch controls appear only while
  playing, not on title, settings, pause, or death screens.
- Non-goals: redesigning menu layouts; iOS on-device validation.

## Acceptance

- [ ] Title screen text is legible and all buttons fit in the window
- [ ] Clicking New Run on the title screen starts a run (verified in the app)
- [ ] Debug HUD panel absent on the title screen, present in game
- [ ] In-game HUD still renders and responds
- [ ] Glyph table test: every glyph uses only bits 7..3
- [ ] `swift test --parallel -c release` passes
- [ ] Xcode macOS Debug build succeeds and the app launches to the title screen
