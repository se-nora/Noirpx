---
id: fix-rendering
title: Correct gameplay viewport scaling and edge input
status: inprogress
priority: 2
track: infra
depends: []
blocked-by: []
areas: [rendering, host]
---

## Why

Gameplay on Retina displays can show a cropped world slice instead of the full
viewport, and mouse input can stop matching rendered cells near world edges.
The visible long edge is intended to remain 509 logical cells regardless of
drawable pixel density.

## Scope

- Review and deliver the existing renderer fix on `agent/fix-rendering`
  (implementation commit `ebc334f`), synchronizing it with current `main`
  before integration.
- Keep material and overlay composition at logical viewport resolution, map
  the fullscreen texture across the complete drawable, and preserve crisp
  pixel-art sampling without per-drawable-pixel CPU scaling.
- Use one world-bounds-clamped, interpolated viewport for both rendering and
  pointer-to-cell mapping. Do not change fixed-tick simulation behavior or let
  rendering mutate simulation state.
- Preserve focused regression coverage for two-axis scaling and Retina input
  at world edges. Leave unrelated `.vscode/launch.json` changes out of scope.

## Acceptance

- The gameplay view displays exactly 509 logical cells on its long edge on
  Retina and 1× displays; Retina backing pixels do not double the visible cell
  count.
- A new Release run renders the full viewport, advances over time, and does not
  show the narrow-slice/stretched-edge artifact.
- Mouse aim and painting map to the rendered cell at the center and both world
  edges.
- The focused scaling and input viewport tests pass, and the macOS Release app
  builds. Record local frame-rate observations without presenting them as
  iPhone performance evidence.
