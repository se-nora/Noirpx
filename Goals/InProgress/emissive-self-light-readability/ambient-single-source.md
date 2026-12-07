---
id: ambient-single-source
title: Take the composite's ambient light from one place
status: inprogress
priority: 27
complexity: 2
track: infra
depends: []
blocked-by: []
areas: [rendering, renderer]
group: emissive-self-light-readability
runner: claude
---

## Why

The ambient value 0.15 is written out in several places, and the frame's own
ambient light source is dropped before lighting. Changing how dark the cave
reads (PLAN.md pillar 6), or making it per biome for
`world-background-rendering`, needs coordinated edits today.

## Scope

- One named ambient constant in `Sources/GamePresentation/` (as
  `RenderLightSource.defaultShadowSoftness` is for softness).
  `RenderFrameBuilder` builds the frame's ambient light source from it.
- Frame-based composites (`AppleHost/MetalRenderer.swift`, and any caller of
  `RenderGraph.composite(lighting:)` that has a frame) read the value from the
  frame's ambient source through one accessor.
- Frameless callers (`Sources/CaptureComparison/main.swift`) use the constant.
- `FixturePixels.applyLightMap` loses its literal default.

Non-goals: changing the value, per-biome or coloured ambient, lighting math, and
the unlit (1.0) HUD, title, and loading draws.

## Acceptance

- A grep of `Sources/` and `AppleHost/` finds one definition of the ambient
  value; any other 0.15 left is unrelated and listed in the report.
- A test builds a frame whose ambient source is 0.5 and shows an unlit cell
  composited at half its base colour through the accessor the renderer uses.
- A frame without an ambient source does not silently become 0.15: the behaviour
  is explicit and pinned by a test.
- A lit fixture's composite is byte-identical to bytes captured before the
  change.
- `LightingTests`, `RenderFrameContractTests`, and `RenderGraphTests` pass
  unmodified.
- `scripts/checks.sh <worktree> --quick` and `--full` pass, and the macOS
  Release build launches and shows the cave (screenshot).

## Result

Written at delivery.
