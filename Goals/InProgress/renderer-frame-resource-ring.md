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
