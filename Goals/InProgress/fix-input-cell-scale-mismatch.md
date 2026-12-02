---
id: fix-input-cell-scale-mismatch
title: Fix paint/aim input using stale cell scale after render zoom-out
status: inprogress
priority: 5
track: noita
depends: []
blocked-by: []
areas: [rendering, platform, input]
---

## Why

The world rendering was recently zoomed out: one world cell now appears smaller
on screen (more cells fit the long edge of the window). The PO likes this and
wants to KEEP it — do not revert the rendering change. However, mouse/drawing
input (paint, aim, hover) still maps pointer positions to world cells as if the
old, larger cell size were in effect, so material is painted at a cell offset
from where the cursor visually is.

Render path (what is actually on screen):

- `Sources/GamePresentation/FixtureViewport.swift` — `FixtureViewport.longEdgeCells = 509`
  fixes how many cells span the drawable's long edge; `FixtureViewport(...)` derives
  `columns`/`rows`/`x`/`y`/`width`/`height` (letterboxed) from `drawableWidth`/`drawableHeight`.
- `AppleHost/MetalRenderer.swift` `draw(in:)` — builds the viewport from
  `view.drawableSize` + integer camera target + `worldBounds`, rasterizes a
  `viewport.columns × viewport.rows` texture, and draws it into
  `MTLViewport(originX: viewport.x, originY: viewport.y, width: viewport.width, height: viewport.height)`.
  It also publishes that exact viewport via the `onViewport` callback.

Input path (what the pointer maps through):

- `AppleHost/InputMetalView_macOS.swift` — `cell(atX:y:)` reconstructs its OWN
  `FixtureViewport(drawableWidth: drawableSize.width, drawableHeight: drawableSize.height,
  center: cameraCenter, longEdgeCells: LiveViewport.longEdgeCells, worldBounds: worldBounds)`
  and maps the pointer with `x / bounds.width * drawableSize.width`.
- `AppleHost/InputMetalView.swift` — `LiveViewport.longEdgeCells` mirrors `FixtureViewport.longEdgeCells`.
- `AppleHost/InputMetalView_iOS.swift` — same reconstruction for touch.

Any divergence between the renderer's viewport and the input's reconstructed
viewport (cell count, letterbox offset `viewport.x/y`, drawable-vs-bounds scale,
camera center source, or the `RenderCamera.zoom`/shake from `CameraController`
that rendering applies but input ignores) shows up as paint/aim landing on the
wrong cell.

## Scope

- Find the exact divergence between the viewport `MetalRenderer.draw` renders
  with and the viewport the input views build in `cell(atX:y:)`.
- Preferred fix: make the input views consume the renderer's actual published
  viewport (the `onViewport` callback on `MetalRenderer`/`MetalSurface` already
  delivers the exact `FixtureViewport` per frame) instead of reconstructing a
  possibly-stale one; fall back to replicating the renderer's construction
  exactly (same drawable size, same longEdgeCells, same clamped center, same
  worldBounds, same zoom handling) if sharing is impractical.
- Touch both platforms: `AppleHost/InputMetalView_macOS.swift` and
  `AppleHost/InputMetalView_iOS.swift`; shared logic goes in
  `AppleHost/InputMetalView.swift` (`LiveViewport`) or `FixtureViewport`.
- Add a headless test asserting that for a set of sample drawable points,
  input `cell(atX:y:)` mapping equals `FixtureViewport.cell(atX:y:)` of the
  viewport the renderer draws with (same center, bounds, drawable size).
- Do NOT change `FixtureViewport.longEdgeCells` or any rendering output — the
  zoomed-out look stays. Do NOT change simulation code.

## Acceptance

- [ ] Paint drag lands material exactly under the mouse cursor at the current
      (smaller) cell size — verified visually in the macOS build
- [ ] Aim/hover highlight cell matches the cell under the cursor
- [ ] iOS touch paint/aim maps with the same viewport as the renderer
- [ ] World-edge clamping (`worldBounds`) behavior unchanged — no paint outside bounds
- [ ] New headless test: input mapping == renderer viewport mapping for sample points
- [ ] Rendering output unchanged (longEdgeCells = 509, same textures/viewport)
- [ ] All existing tests pass; macOS app builds
- [ ] `goalq.py validate` exits 0
