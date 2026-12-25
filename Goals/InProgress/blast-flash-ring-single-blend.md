---
id: blast-flash-ring-single-blend
title: Blend each blast-flash pixel once, however many flash cells cover it
status: inprogress
priority: 41
complexity: 4
track: noita
depends: [overlay-color-channel-order, metal-flash-pixel-parity, particle-layer-blend-dedupe]
blocked-by: []
areas: [rendering, renderer]
runner: claude
---

## Why

A blast flash is a set of cells (`BlastFlash.cells`, up to 128) with one
creation tick, so `FixturePixels.blastFlashFade` gives one alpha for the whole
flash. The renderers loop over the cells and blend the flash colour onto the
cell pixel and onto every pixel of that cell's shockwave ring. A pixel covered
by the rings of several cells, or by a cell and another cell's ring, is
blended once per covering cell. With n covering cells its effective alpha is
`1 - (1 - alpha)^n`, so the ring of a multi-cell blast stays near full
strength until the last ticks while a single-cell blast fades evenly. The fade
the player sees depends on how many cells the blast touched (PLAN.md pillar 6,
readable presentation).

The loop exists four times: `RenderGraph.composite`, `MetalRenderer.draw`, and
the two `FixturePixels` rasterize paths.

## Scope

- Rule: the flash covers the union of all flash-cell pixels and all ring
  pixels, and each covered pixel is blended exactly once with the fade alpha
  of the frame. Because the alpha is the same for every cell, "strongest
  covering cell" and "union of coverage" are the same rule.
- One function in `Sources/GamePresentation/FixturePixels.swift` (next to
  `blendBlastFlash`) applies the whole flash to an RGBA buffer for a frame,
  camera and viewport: it derives the fade, collects coverage, and blends once
  per covered pixel. `RenderGraph.composite`, `MetalRenderer.draw` and both
  `FixturePixels` rasterize paths call it; their four loop copies go.
- Coverage bookkeeping is deterministic and bounded by the viewport (for
  example a per-frame bit mask of the viewport); no per-pixel allocation.
- `Tests/GamePresentationTests/OverlayColorTests.swift`: the per-age fade
  table holds for any number of flash cells.
- `explosion-flash` showcase scenario: its test also covers a ring pixel.

Non-goals: flash lifetime, shockwave radius or shape, flash colour, the
position of the flash step relative to lighting, moving the flash into a
shader.

## Acceptance

- Unit test: for a flash of 1 cell and a flash of 8 adjacent cells, a ring
  pixel covered by several cells and a flash-cell pixel both equal
  `blendBlastFlash(onto: base, alpha: fade.alpha)` exactly at every age
  0..<`BlastFlash.maxLifetimeTicks`, and equal the base at the maximum age.
  The test is named for the intent (one blend per pixel regardless of cell
  count).
- The same holds on all entry paths: `RenderGraph.composite`, both
  `FixturePixels` rasterize paths (existing `testFixturePathsFlashFade`
  extended to a multi-cell flash), and the Metal path (the
  `metal-flash-pixel-parity` ring-pixel cases pass with the tolerance
  unchanged).
- `grep -rn "blendBlastFlash(rgba" Sources AppleHost` shows calls only inside
  the one shared flash function.
- Showcase: the `explosion-flash` scenario test asserts that a ring pixel at a
  mid age shows the single-blend value; render with
  `.build/release/CaptureComparison --scenario explosion-flash --out .goal/showcase/explosion-flash.mp4`
  and put the absolute MP4 path in the QA evidence. The scenario length stays
  justified by its measured events.
- `scripts/checks.sh --full` passes; the macOS app builds and launches.

## Result

Written at delivery.
