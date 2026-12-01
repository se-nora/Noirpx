---
id: camera-follow-interpolation
title: Camera follow + lerp/shake/zoom + frame interpolation
status: inprogress
priority: 14
track: noita
depends: [render-frame-contract]
blocked-by: []
areas: [rendering, platform]
group: rendering-pipeline-foundation
---

## Why

The current camera instantly snaps to the character center each frame (`FixtureViewport` centered on `FixtureCharacter.cameraCenter`). For smooth visuals at any display rate, the camera must interpolate between simulation ticks (60 Hz) and display frames (variable). Additionally, screen shake on explosions/impacts and zoom on events add game feel. The renderer owns the display clock and interpolates; simulation publishes the target.

## Scope

- **Simulation publishes** in `RenderFrame.camera`:
  - `targetCenter: SIMD2<Float>` — exact character center at tick boundary (sub-cell)
  - `zoom: Float` — target zoom (1.0 = native)
  - `shake: ShakeState?` — `ShakeState { trauma: Float, decay: Float }` (trauma added on events, decays per frame)
- **Renderer interpolates** (in `CompositePass` or camera controller):
  - Holds `previousFrame: RenderFrame?` and `currentFrame: RenderFrame`
  - `alpha = (displayTime - previousFrame.tickTime) / tickInterval` clamped to [0, 1]
  - `cameraCenter = lerp(previousFrame.camera.targetCenter, currentFrame.camera.targetCenter, alpha)`
  - `cameraZoom = lerp(previousFrame.camera.zoom, currentFrame.camera.zoom, alpha)`
  - `shakeOffset = perlin2D(frameIndex) * currentFrame.camera.shake.trauma^2` (trauma decays each display frame: `trauma = max(0, trauma - decay * deltaTime)`)
  - Viewport constructed from interpolated `cameraCenter`, `cameraZoom`, `shakeOffset`
- **Events that add trauma**:
  - Explosion: `trauma += 0.3 * (radius / 20)` at explosion center (falloff with distance)
  - Creature impact: `trauma += 0.15`
  - Player hit: `trauma += 0.25`
  - Level transition: `zoom` animates 1.0 → 1.2 → 1.0 over 60 ticks
- **Headless test**: validates interpolation math, shake decay, zoom curves deterministically

Out of scope: Camera bounds (already in `FixtureViewport`), cinematic cameras, multiplayer split-screen.

## Acceptance

- Camera follows character smoothly at 60 FPS, 120 FPS, 30 FPS (interpolation produces sub-tick positions)
- Screen shake triggers on explosions/impacts; decays smoothly over ~1 second
- Zoom animates on level transitions and boss encounters
- No jitter when simulation catches up (multiple ticks per frame): interpolates between last two published frames
- Headless test `CameraInterpolationTests` validates:
  - Lerp produces smooth positions between two known frames
  - Shake trauma decays deterministically per frame
  - Zoom curve matches spec (ease-in-out)
  - Multiple ticks per frame: alpha based on display time vs. current frame tick
- `swift test --parallel -c release` passes
- Manual verification: macOS app at 60/120 FPS shows smooth follow, no stutter