---
id: renderer-frame-resource-ring
title: Reuse per-frame Metal lighting resources through an in-flight ring
status: inprogress
priority: 40
complexity: 5
track: perf
depends: [lighting-tile-light-culling]
blocked-by: []
areas: [renderer]
runner: claude
group: ""
---

## Why

Every frame, `MetalRenderer` allocates the attenuation texture, the light
buffer, and both tile-list buffers, and no semaphore bounds the frames in
flight (`AppleHost/MetalRenderer.swift`, lighting block). Allocation churn and
unbounded frames in flight are a frame-time and memory risk on iOS.

## Scope

A fixed ring (for example 3) of reusable lighting buffers and textures in
`MetalRenderer`, grown when a frame needs more and never shrunk below the
current frame's need, plus a semaphore that bounds frames in flight. Rendering
output does not change. No simulation or `GamePresentation` change.

## Acceptance

- In steady state the lighting block makes no `MTLBuffer` or `MTLTexture`
  allocation per frame, shown by a renderer test or an instrumented counter
  over at least 120 frames.
- At most N command buffers are in flight. A test or a log shows the
  semaphore wait/signal is balanced, including on encoder- and buffer-failure
  paths (the CPU fallback still reports once).
- The `LightingMetalTests` parity tests and AppleHost renderer tests stay
  green, and `scripts/checks.sh --quick` passes.
- A Release macOS launch with a before/after seed-42 screenshot shows no
  lighting change (2/255 tolerance, animated content excepted).

## Result

The lit path now reuses its material, light, HUD and attenuation textures and
its light, tile-offset and tile-index buffers through a three-slot in-flight
ring (`AppleHost/LightingFrameRing.swift`). A semaphore bounds command buffers
in flight to three, including the loading, HUD-only and canvas-quad paths.
Buffers grow and never shrink; textures keep the exact frame size. Hosted tests
show no new ring resources over 120 lit frames of a static scene.

- `LightAttenuationMask.fill` is a new public function in `GamePresentation`
  that fills an existing texture. It is a narrow exception to the goal's
  "no `GamePresentation` change" scope.
- The main thread now blocks when a fourth frame would be issued. If the GPU
  hangs, it blocks indefinitely.
- No showcase scenario or UI catalog entry: pure performance change with no
  intended visible difference.
- Hosted AppleHost tests are not part of `scripts/checks.sh --quick`; they ran
  as a targeted Release run.

Unverified:

- Cave-run lighting equality to 2/255. The headless host cannot capture at a
  chosen tick, so before/after frames are at different ticks. No visible
  lighting change; the differences (0.26% of pixels for the closest pair, one
  tick apart) sit on lava, glow and terrain edges. Same-build pairs differ on
  0.06% to 0.39%. The title screen is pixel-identical.
- Physical iPhone behavior and performance (the iOS simulator was only built).
- Any frame-time or memory gain: none was measured.
- Behavior when the GPU hangs.
