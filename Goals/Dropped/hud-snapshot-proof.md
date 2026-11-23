---
id: hud-snapshot-proof
title: Render the real HUD for merge reports
status: dropped
priority: 10
track: infra
depends: []
blocked-by: []
areas: [hud,tests-infra]
---

## Why
Merge reports show the headless `CaptureComparison` overlay, which reimplements a reduced HUD and cannot show `HUDControls`, the crafting panel, or the real host layout.

## Scope
Was: extract the host HUD composition and render it offscreen with `NSHostingView`.

## Acceptance
Was: an `HUDSnapshot` executable writing the real HUD to PNG.
