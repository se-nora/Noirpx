---
id: blast-flash-ring-single-blend
title: Blend each shockwave ring pixel once, however many flash cells cover it
status: planning
priority: 40
track: noita
depends: [overlay-color-channel-order]
blocked-by: []
areas: [rendering, renderer]
---

## Why

The blast flash is one age-faded source-over blend per flash cell. A ring pixel
covered by several flash cells is blended once per covering cell, so a
multi-cell blast shows a near-unfaded ring while a single-cell blast fades
cleanly to nothing at age 12. The fade the player sees depends on how many
cells the blast touched, which was not the intent.

## Scope

- Decide the rule: one blend per pixel, with the strongest covering cell or the
  union of coverage deciding the alpha.
- Apply it in the shared `FixturePixels.blendBlastFlash` path so
  `FixturePixels`, `RenderGraph`, and `MetalRenderer` stay in agreement.
- Out of scope: flash lifetime, shockwave shape, flash colour.

Open questions:

- Strongest cell or accumulated coverage (capped)? The former keeps the fade
  table from `OverlayColorTests` valid for every blast size.
- Does the Metal path need a different formulation (per-pixel in the shader
  rather than per-cell on the CPU), and how is parity pinned
  (see `metal-flash-pixel-parity`)?

## Acceptance

To be written by the refinement pass.

## Result

Written at delivery.
