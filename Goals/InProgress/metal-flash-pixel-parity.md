---
id: metal-flash-pixel-parity
title: Pixel-test the Metal overlay composite (blast flash, particles) against the CPU RenderGraph
status: inprogress
priority: 38
complexity: 5
track: noita
depends: [overlay-color-channel-order]
blocked-by: []
areas: [renderer, rendering, tests-infra]
runner: claude
---

## Why

`MetalRenderer.draw` builds its overlay on the CPU with its own copies of the
particle-layer blend and the blast-flash loop (`AppleHost/MetalRenderer.swift`,
the layer loop after the base composite and the flash loop that follows it).
The CPU path (`RenderGraph.composite`) is pinned per flash age by
`OverlayColorTests`, but no test reads a pixel back from the Metal path:
`MetalRendererTests` only checks that a lit frame draws without errors and
that the atlas rule holds. A regression in how the Metal path feeds the flash
or the particle layer (age, position, order relative to lighting) passes every
test today.

This test is the safety net for the two refactors that share those copies:
`particle-layer-blend-dedupe` and `blast-flash-ring-single-blend`.

## Scope

- New cases in `AppleHostTests/MetalRendererTests.swift` (the suite
  `scripts/checks.sh --full` already runs with
  `-only-testing:AppleHostTests/MetalRendererTests`).
- Render through `MetalRenderer` into an offscreen target (the renderer's
  `frameTargetProvider` / `FrameTarget`; `AppleHost/Headless/HeadlessHost.swift`
  shows the texture readback with `getBytes`) and read the RGBA bytes back.
- Drive the frames from sandbox playback of the `explosion-flash` scenario
  (its burst is at tick 9), the same route `testSandboxTicksRefreshChunkPixels`
  uses, so the frame under test is one the app really draws.
- Build the same frame through the CPU `RenderGraph` composite with the same
  camera, viewport and lights, and compare pixels outside the HUD panel
  region.
- Compared pixels:
  - a blast-flash cell pixel and a shockwave ring pixel at flash age 0, at one
    mid age, and at age `BlastFlash.maxLifetimeTicks` (no flash);
  - one pixel covered by a translucent particle (alpha strictly between 0 and
    255) from the particle layer.
- Tolerance is one named constant in the test, at most 4/255 per channel. It
  covers the only intended difference: lighting is applied by the fragment
  shader in the Metal path and in integer arithmetic on the CPU path.
- The test needs a Metal device and obtains it the way the suite already does
  (`XCTUnwrap(MTLCreateSystemDefaultDevice())`): no silent skip.

Non-goals: changing flash or particle behaviour, HUD pixels, other overlays,
GPU timing, the Linux/SwiftPM test tier (the suite is Apple-host only).

## Acceptance

- `xcodebuild test` with `-only-testing:AppleHostTests/MetalRendererTests`
  (as in `scripts/checks.sh --full`) passes and includes the new cases.
- For every compared pixel, each channel of the Metal readback is within the
  named tolerance of the CPU composite.
- The test discriminates: at age 0 the flash pixel differs from the same pixel
  of the age-12 frame by more than four times the tolerance in at least one
  channel, and the test asserts that. The particle pixel differs from both
  its source colour and the frame without the particle by more than the
  tolerance.
- Mutation evidence in `## Result`: with the flash loop of
  `MetalRenderer.draw` disabled locally, the new flash case fails; with the
  particle blend replaced by an opaque overwrite, the particle case fails.
  Both mutations are reverted before delivery.
- No production source changes. Tests-only pass: no showcase scenario.

## Result

`MetalRendererTests` now renders `explosion-flash` frames through
`MetalRenderer` and compares read-back pixels with the CPU `RenderGraph` lit
composite, within 4/255 per channel (largest measured difference: 1). Flash
pixel at ages 0, 3 and 12; a ring pixel and an overlapping-rings pixel at ages
3 and 12; a particle pixel with alpha 127 at age 9. Tests only, no showcase
scenario.

- Ages count from the published frame tick of the burst (10; the scenario calls
  it tick 9): the published flash tick stops matching once the flash expires at
  age 12. There is no ring at age 0.
- Frames are lit by one light at ambient 0.5.

Mutation evidence (each reverted; `AppleHost/` and `Sources/` are unchanged):

- Flash loop disabled, flash/ring case fails: `("97") is greater than ("4") -
  flash age 0 tick 10 cell (28, 4) screen (285, 355) Metal [19, 23, 15] CPU
  [116, 38, 30]`
- Particle blend made opaque, particle case fails: `("45") is greater than
  ("4") - particle alpha 127 age 9 tick 19 cell (35, 19) screen (355, 205)
  Metal [111, 33, 25] CPU [66, 30, 20]`
- Ring drawn for the first flash cell only, overlapping-rings pixel fails:
  `("18") is greater than ("4") - overlapping rings age 3 tick 13 cell (23, 27)
  screen (235, 125) Metal [92, 35, 27] CPU [110, 37, 29]`

Checks: `MetalRendererTests` 24 of 24 passed; `scripts/checks.sh --quick`
passed.

Not verified: parity under the scenario's own point or shadow lights, where the
light is not uniform, at other drawable sizes, with a follow camera or for
alpha. The first two mutations ran before the overlapping-rings pixel was added
and were not rerun. Nothing was checked on screen or on iOS devices.
