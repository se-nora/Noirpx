---
id: camera-subpixel-follow
title: Scroll the camera at screen-pixel granularity
status: todo
priority: 24
complexity: 6
epic: graphics
depends: [noita-view-width, pointer-cell-follows-camera, render-graph-composed-frame]
blocked-by: []
areas: [rendering, renderer, app-host]
runner: claude
refinement-costs: 2.19
refinement-costs-architect: 0.84
refinement-costs-manager: 1.22
refinement-costs-po: 0.13
---

## Why

PLAN.md, pillar 5 (a readable, responsive picture): the follow camera is
interpolated as a float, but the renderer rounds it to whole cells before
drawing. At 427 cells of view width a cell is about 4.5 to 6 screen pixels, so
walking scrolls in visible steps (at 120 Hz: 4.5, 0, 4.5, 0 pixels). The witch
is drawn at quarter-cell precision against that rounded camera, so she should
also shake by 2 to 3 pixels while walking (derived from the code, not yet
observed).

Decision: yes, scroll at screen-pixel granularity. It is presentation only and
reversible, so no spike.

## Scope

Design (architect, from reading the code):

- `FixtureViewport` keeps its integer `center` and gains `scroll`, -0.5..0.5
  cells per axis: the camera fraction rounded to whole drawable pixels. It is 0
  on any axis where the world or safe-area clamp changes the center, or where
  the fraction points past a limit.
- A run draws a grid padded to columns+2 by rows+2 around the same center
  (constant size, so textures and buffers are reused). Cell layers, masks, the light
  texture, unloaded fill, exit marker, witch and hat use that grid; the passes
  receive exactly the integer center as their camera.
- World, light, witch and hat sample at
  `(uv * (columns, rows) + (1 + scroll.x, 1 - scroll.y)) / (columns + 2, rows + 2)`
  (y is flipped). The HUD keeps plain `uv`.
- `FixtureViewport.cell(atX:y:)` includes the scroll, so aim and paint on both
  platforms follow; `BrushPointerSample` carries it for the brush outline.
- The CPU function that finishes a composed frame
  (`render-graph-composed-frame`) applies the same scroll so tests can compare
  with Metal.
- Sandbox and showcase playback get no padding and zero scroll.
- Traps: `MetalRenderer` must not keep a fraction after a clamp moves the
  center; glint and shadow masks treat cells outside the grid as clear
  (`LightingPass`), so the outermost visible cells may differ slightly; visible
  chunks and unloaded fill must cover the spare ring; the viewport sent to the
  worker stays unpadded; small camera shakes become visible.
- Files: `Sources/GamePresentation/` (`FixtureViewport`, `RenderGraph`, brush
  outline), `AppleHost/MetalRenderer.swift` and its shader, their tests,
  PLAN.md (the interpolation and camera sections).
- Evidence: hosted tests with a set `frameClock`, a filmstrip
  from that CPU function at alpha 0, 0.25, 0.5, 0.75, 1 before and after, and headless
  stills while walking. None of these show vsync jitter, perceived smoothness
  or lag, 120 Hz or iPhone behaviour: record those as unverified.

Out of scope: creatures, projectiles and lights still moving in whole cells;
levitation's uneven 1, 2 cell steps; the one-tick camera lag; camera zoom
(`camera-zoom-effects`); shake strength (`camera-shake-visible`); when pointer
cells refresh (`pointer-cell-follows-camera`).

## Acceptance

- A camera move of a quarter cell shifts the drawn world by
  `round(0.25 * cell size in pixels)` screen pixels, and the HUD does not move.
- At several scroll values, a pointer maps to the cell drawn under it at the
  center and the four corners, with both platforms' mappings.
- At every clamped world or safe-area edge the scroll is 0 and nothing outside
  the allowed band appears.
- While walking, the witch's screen position stays within 1 pixel across alpha
  0 to 1.
- With synthetic 60 Hz and 120 Hz frame times, the per-frame scroll while
  walking is within 1 pixel of even.
- Sandbox and scenario output is byte-identical to before; Metal/CPU parity
  tests pass, and any changed expectation is explained.
- PLAN.md describes the behaviour and records the decision and its reason.

## Result
