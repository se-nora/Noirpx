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
- Box labels pass `(boxHeight - lineHeight) / 2` as `baselineFromTop`, which
  the rasterizer treats as a baseline, so labels sit on or above the top
  edge of their buttons.
- Menu screens re-rasterize and re-upload an unchanged frame 60 times a
  second, so the app uses a lot of CPU while idle on the title screen.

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
  (used by the title logo). `BitmapFont.centeredBaseline(inHeight:)` centers a
  label in its box; every box label uses it.
- The loading screen draws at the HUD canvas as well.
- Menu frames redraw only when the HUD state or canvas changes.
- The SwiftUI debug HUD panel and iOS touch controls appear only while
  playing, not on title, settings, pause, or death screens.
- Non-goals: redesigning menu layouts; iOS on-device validation.

## Acceptance

- [x] Title screen text is legible and all buttons fit in the window
- [x] Clicking New Run on the title screen starts a run (verified in the app)
- [x] Debug HUD panel absent on the title screen, present in game
- [x] Idle title screen CPU is low (about 2% in a Debug build)
- [x] In-game Metal HUD bar checked without the debug panel over it: not
      visible, same on `main`; tracked as `ingame-hud-bar-missing`
- [x] Glyph table test: every glyph uses only bits 7..3
- [x] `swift test --parallel -c release` passes
- [x] Xcode macOS Debug build succeeds and the app launches to the title screen

## Result

Implemented on `agent/fix-title-screen-resolution`: new
`Sources/GamePresentation/HUDCanvas.swift`; changes to `BitmapFont`,
`DisplayList` (`DisplayTextRun.scale`), `DisplayListRaster`, `GameUI`,
`HUDLayout`, and `AppleHost/MetalRenderer.swift`, `GameModel.swift`
(`updateHUDCanvas`), `HostView.swift`. Tests: `HUDCanvasTests`,
`TitleScreenLayoutTests.testTitleFitsHUDCanvasAcrossWindowSizes`.

Verified on macOS (Debug, window 1159 × 612 pt): the title renders crisp and
fits; New Run → seed entry → Random → Start shows the loading screen and
then the run; the SwiftUI debug panel shows only in game. Idle title CPU
about 2%. `swift test --parallel -c release`: 1481 tests pass.
`GameModelTitleScreenTests` (Xcode): 25/25 pass when run alone. In a full
`AppleHostTests` run made while `swift test` was also running, two
loading-screen tests hit their 20 s wait timeout (CPU contention).

In-game render FPS in Debug is about 2 on this branch and on `main` alike
(world chunk rasterization dominates; HUD raster is under 1% of the
main-thread samples); the Release build runs at 60 FPS. Daily Run also
starts a run. With the debug panel hidden the Metal HUD bar is not visible
in game, in Release builds of both this branch and `main`; follow-up goal
`ingame-hud-bar-missing`. Seed entry left open after the N hotkey:
follow-up goal `seed-entry-hotkey-run-start`. Not verified: iOS. The iOS
Simulator build fails on `main` and on this branch with the same errors in
untouched lines (`InputMetalView_iOS.swift`, `ChunkAtlas.swift`); follow-up
goal `ios-simulator-build-broken`. Reviewer verdict: APPROVE after one
CHANGES round (8 findings fixed, including Wand Edit button labels and iOS
accessibility frames).
