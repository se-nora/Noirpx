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

The ambient value has one definition,
`RenderLightSource.defaultAmbientLevel`. `RenderFrameBuilder` builds the
frame's ambient source from it, `MetalRenderer` reads it back with the new
`RenderFrame.ambientLevel`, `CaptureComparison` uses the constant, and
`FixturePixels.applyLightMap` has no default. A frame without an ambient source
has ambient 0. Output is unchanged: a pinned lit-fixture composite and the
beacon and cave `CaptureComparison` captures are byte-identical to the base.
No showcase scenario: pure refactor with nothing new to see.

Checks before delivery: focused suites and `scripts/checks.sh --quick` passed.

Other 0.15 hits in `Sources/` and `AppleHost/`, all unrelated:
`CaveBiomeRoster.swift:279` (ice density), `CameraController.swift:57`
(camera trauma), `RenderFrame.swift:316` (trauma comment). Tests that pass
`ambient: 0.15` literally were left unchanged.

Unverified:
- The macOS Release screenshot. The build succeeded, but the launched app
  opened no window in two attempts; a control launch of `main` was denied by
  permissions, so it is unknown whether `main` does the same. It may share the
  cause of `full-gate-test-host-hang` (not confirmed).
- The on-screen Metal composite and brightness were not looked at.
- Nothing was run on a physical iPhone.
