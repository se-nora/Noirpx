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
`RenderLightSource.defaultAmbientLevel` (0.15). `RenderFrameBuilder` builds the
frame's ambient source from it, `MetalRenderer` reads it back through the new
`RenderFrame.ambientLevel`, `CaptureComparison` uses the constant, and
`FixturePixels.applyLightMap` no longer has a default. A frame without an
ambient source has ambient 0, pinned by
`testFrameWithoutAmbientSourceHasZeroAmbient` and documented in PLAN.md.
Output is unchanged: a pinned lit-fixture composite and the seed-42 beacon and
cave `CaptureComparison` captures are byte-identical to the base. No showcase
scenario: pure refactor with nothing new to see.

Other 0.15 hits in `Sources/` and `AppleHost/`, all unrelated:
`CaveBiomeRoster.swift:279` (ice density), `CameraController.swift:57`
(camera trauma), `RenderFrame.swift:316` (trauma comment). Tests that pass
`ambient: 0.15` literally were left unchanged.

Checks: focused suites (62 tests, 0 failures, incl. LightingMetalTests) and
`scripts/checks.sh --quick` (twice) passed. The delivery run of
`merge-goal.sh --checks full` passed the Release unit tests (xctest 1954
passed, 36 skipped; swift-testing 31 passed) and the macOS Debug build, then
failed at `MetalRendererTests macOS Release` (hosted xcodebuild test): "The
test runner hung before establishing connection" after about 350 s, with no
test executed. This is the test-host hang recorded in
`full-gate-test-host-hang` (seen twice for `run-load-transition` the same day),
not an assertion failure. Per the project-owner rule, the step was not rerun,
and the goal was delivered with `--checks quick`. The macOS Release build
launched from the goal worktree and showed the cave (New Run -> Random ->
Start; `build/launch/cave-rendered.png`). An earlier launch the same day opened
no window twice; the later launch did, and the cause of the earlier failure
was not found.

Unverified:
- `AppleHostTests/MetalRendererTests` (macOS Release, hosted) did not run: the
  test host hung before connecting during the full-tier delivery check, so the
  MetalRenderer change has no hosted-test result.
- No before/after pixel comparison of the on-screen Metal composite; byte
  identity is shown only for the headless captures.
- Nothing was run on a physical iPhone.
