---
id: renderer-lighting-fallback-not-host-error
title: CPU lighting fallback is logged, not reported as a host error
status: planning
priority: 45
track: infra
depends: [host-error-visible]
blocked-by: []
areas: [app-host, renderer]
runner: claude
complexity: 3
---

## Why
PLAN.md pillar 4: explicit failure reports are for failures a run cannot recover
from. The CPU lighting fallback still draws the game, but its warning reaches
`GameModel.errorMessage`: it shows as a banner and disables flask, paint and dig
through the `errorMessage == nil` guards in `AppleHost/GameModel.swift`.

## Scope
`AppleHost/MetalRenderer.swift`: `reportLightingFailureOnce` keeps its once-only
`NSLog` but no longer calls `onError` (via `report`). Update the hosted tests
that rely on that warning (check `LightingFrameRingTests`, `MetalRendererTests`,
`WitchMetalTests`) without losing fallback detection: `MetalRendererTests`
detects a fallback today only because `onError` must never fire, so it would
pass silently on CPU lighting afterwards and needs another observable.
Out of scope: other `report` calls, frame failures, the input guards, banner
layout, fallback pixels.

## Acceptance
- With GPU lighting unavailable, the frame is lit by the CPU path, the warning
  is logged once, `errorMessage` stays nil, and flask, paint and dig work.
- Fatal renderer errors and failed frames still reach `errorMessage`.
- Hosted tests cover both; the macOS app builds and launches muted.

## Result
Written at delivery.
