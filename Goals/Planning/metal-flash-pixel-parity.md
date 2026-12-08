---
id: metal-flash-pixel-parity
title: Pixel-test the Metal blast flash against the CPU RenderGraph composite
status: planning
priority: 40
track: noita
depends: [overlay-color-channel-order]
blocked-by: []
areas: [renderer, rendering]
---

## Why

The CPU blast-flash path is pinned per age by `OverlayColorTests`. The
`MetalRenderer` flash path calls the same shared blend function but has no
pixel test of its own, so a regression in how the Metal path feeds it (age,
position, ordering relative to lighting) would pass every test.

## Scope

- Add a `MetalRendererTests` case that renders a blast-flash frame through
  `MetalRenderer`, reads back a flash pixel, and compares it with the same
  pixel from the CPU `RenderGraph` composite, within a stated tolerance.
- Cover at least age 0, a mid age, and age 12 (no flash).
- Out of scope: changing flash behaviour, other overlays, GPU timing.

Open questions:

- Which tolerance does the Metal readback need (colour space, rounding)?
- Does the test run in the default tier on CI hardware without a GPU, or does
  it need to skip and report that it skipped?

## Acceptance

To be written by the refinement pass.

## Result

Written at delivery.
