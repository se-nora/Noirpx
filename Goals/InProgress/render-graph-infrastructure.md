---
id: render-graph-infrastructure
title: Render graph + headless test mode
status: inprogress
priority: 2
track: noita
depends: [render-frame-contract]
blocked-by: []
areas: [rendering]
group: rendering-pipeline-foundation
---

## Why

The current `MetalRenderer` is a monolithic ~200-line class that does full-frame CPU rasterization, texture uploads, and a single draw call. To support layered rendering, GPU-driven passes, and testability, we need a render graph abstraction: ordered render passes (layers), a render context, and a headless execution path that validates frame structure without a Metal device.

## Scope

- Define `RenderLayer` enum in `GamePresentation`: `background`, `materials`, `creatures`, `projectiles`, `particles`, `lighting`, `ui`
- Define `RenderPass` protocol: `func execute(context: RenderContext, frame: RenderFrame) -> LayerOutput`
- Define `RenderContext`: `viewport: FixtureViewport`, `frameIndex: UInt64`, `interpolationAlpha: Float`, `device: MTLDevice?` (nil in headless)
- Define `LayerOutput`: `pixels: [UInt8]` (RGBA, viewport.width × viewport.height × 4) + metadata (renderedChunks, drawCalls, etc.)
- Implement `RenderGraph` with ordered passes; default graph replicates current pipeline:
  1. `BackgroundPass` — clear to dark color
  2. `MaterialPass` — rasterize chunks (current `FixturePixels.rasterize` material loop)
  3. `CreaturePass` — draw creatures (current creature loop)
  4. `ProjectilePass` — draw projectiles (current projectile loop)
  5. `ParticlePass` — draw debris/particles (current debris loop)
  6. `LightingPass` — build light map + apply (current `FixturePixels.lightMap` + `applyLightMap`)
  7. `UIPass` — `DisplayListRaster` overlay
- `MetalRenderer` becomes a thin wrapper: creates `RenderGraph`, executes passes, uploads final composite to GPU
- Headless mode: `RenderGraph.executeHeadless(frame: RenderFrame, viewport: FixtureViewport) -> [LayerOutput]` runs without `MTLDevice`, returns layer pixel buffers for validation

Out of scope: Actual GPU implementations of passes (stay CPU for parity), visual changes, interpolation logic.

## Acceptance

- `RenderGraph` executes 7 passes in order; each pass returns `LayerOutput` with correct dimensions
- Headless test `RenderGraphTests` validates:
  - Same `RenderFrame` + viewport produces identical final composite pixels as current `MetalRenderer` (parity)
  - Layer ordering: each pass output can be inspected independently
  - No `MTLDevice` required for headless execution
  - Deterministic: same inputs → same layer outputs
- `MetalRenderer` refactored to use `RenderGraph`; `swift test --parallel -c release` passes
- Existing `GamePresentationTests` and `FixturePixelsTests` pass unchanged
- No visual regression (CaptureComparison frames match)