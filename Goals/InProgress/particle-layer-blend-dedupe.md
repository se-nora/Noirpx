---
id: particle-layer-blend-dedupe
title: One shared overlay composite for the dynamic layers (particle source-over included)
status: inprogress
priority: 40
complexity: 4
track: noita
depends: [overlay-color-channel-order, metal-flash-pixel-parity]
blocked-by: []
areas: [rendering, renderer]
runner: claude
---

## Why

The step that puts the dynamic layers over the material base (projectiles
opaque, particles source-over, creatures opaque) exists three times:

- `RenderGraph.composite` with its private `blendParticleLayerOver`
  (`Sources/GamePresentation/RenderGraph.swift`);
- an inline copy of the whole layer loop in `MetalRenderer.draw`
  (`AppleHost/MetalRenderer.swift`);
- a second private `MetalRenderer.blendParticleLayerOver` that has no caller.

All three use the same integer formula today
(`(src * srcA + dst * (255 - srcA)) / 255`, opaque fast path at alpha 255,
skip at alpha 0). Copies of per-channel arithmetic drift apart; that class of
bug is what `overlay-color-channel-order` removed for the blast flash. The CPU
capture path and the app must show the same pixels by construction.

## Scope

- One public function in `GamePresentation` that composites layers 2..<5 of a
  `RenderGraph` layer list onto an RGBA buffer: opaque overwrite for
  projectiles and creatures, source-over for the particle layer. It lives next
  to `RenderGraph.composite`, which calls it.
- `MetalRenderer.draw` calls the same function in place of its inline loop.
- Delete the caller-less `MetalRenderer.blendParticleLayerOver` and the
  private `RenderGraph` copy if the shared function replaces it.
- The blend formula, layer order and layer indices stay as they are.

Non-goals: the blast-flash step (`blast-flash-ring-single-blend` owns it), the
material base and atlas (`renderer-atlas-effective-incremental`), lighting,
performance tuning of the loop.

## Acceptance

- `grep -rn "srcA + d" Sources AppleHost` (the source-over arithmetic) finds
  one implementation; `grep -rn "blendParticleLayerOver" Sources AppleHost`
  finds at most that one definition and its callers, none in `AppleHost`.
- A unit test in `Tests/GamePresentationTests` pins the shared function on a
  hand-built layer list: alpha 0 leaves the destination, alpha 255 overwrites,
  alpha 128 over a known colour gives the exact rounded bytes, and a creature
  pixel covers a particle pixel at the same position.
- Output is byte-identical: `swift test` passes with existing render tests
  unmodified, and the `metal-flash-pixel-parity` cases in
  `AppleHostTests/MetalRendererTests` pass unmodified.
- `scripts/checks.sh --full` passes; the macOS app builds and launches.
- Pure refactor: no showcase scenario.

## Result

Written at delivery.
