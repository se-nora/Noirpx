---
id: fix-release-rendering-black-screen
title: Fix Release-only black screen (Metal shader error + camera/light misalignment)
status: todo
priority: 1
track: noita
depends: []
blocked-by: []
areas: [rendering, platform]
group: rendering-pipeline-foundation
---

## Why

The Release build had a black screen ("Could not initialize renderer") due to a Metal shader compile error: bare `sampler` used as a value in `fragmentMain` (`image.sample(sampler, in.uv)`). Metal `sampler` is a type, not a value — this only fails in Release due to optimization level.

Additionally, three rendering bugs were found after the shader fix:
1. **First-frame camera snap**: Camera started at (0,0) and interpolated toward character, putting character light in top-left on launch.
2. **RenderFrame not published in time**: `HostView` only rendered when `model.renderFrame != nil`, but `renderFrame` was only set in `updateCameraState()` — called by `MetalRenderer.draw()` after the check.
3. **Light/world position mismatch**: `lightMapFromRenderFrame` used `viewport.center` (clamped Int) while `rasterizeFromRenderFrame` used `camera.position` (unclamped Float). When camera clamps at world edges, lights (lava, character) diverged from world geometry.

## Scope

- **MetalRenderer.swift**:
  - Add explicit `sampler smp [[sampler(0)]]` parameter to `fragmentMain`
  - Create `MTLSamplerState` (linear, clamp-to-edge) in `init`
  - Bind sampler via `encoder.setFragmentSamplerState(samplerState, index: 0)`
- **GameModel.updateCameraState()**:
  - Snap `cameraState.currentPosition = targetPos` on first frame (`lastDisplayTime == 0`)
- **GameModel.update()**:
  - Publish `renderFrame = bundle.renderFrame` each tick so it's available before draw
- **FixturePixels.lightMapFromRenderFrame()**:
  - Add optional `camera: RenderCamera?` parameter
  - Use `camera.position` (Double) for light pixel coordinates with proper rounding
  - Fall back to `viewport.center` for legacy calls
- **MetalRenderer.draw(in:)**:
  - Pass `camera` to `lightMapFromRenderFrame` (same camera used for rasterization)

## Acceptance

- Release build succeeds (`xcodebuild -configuration Release`)
- macOS app launches without "Could not initialize renderer"
- Character light centered on character (not top-left) on first frame
- Camera smoothly follows character from launch (no initial jump from 0,0)
- Emissive materials (lava, pitch, oil) light up at correct world positions relative to rendered geometry
- Lights track world correctly when camera clamps at world bounds
- `swift test --parallel -c release` passes (excluding pre-existing main branch failures)

## Testing

- Manual: Launch Release app, verify world renders, move with WASD, confirm lights follow
- Headless: Build passes in Release configuration