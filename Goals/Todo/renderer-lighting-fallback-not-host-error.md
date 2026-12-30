---
id: renderer-lighting-fallback-not-host-error
title: CPU lighting fallback is logged, not reported as a host error
status: todo
priority: 45
epic: graphics
depends: [host-error-visible]
blocked-by: []
areas: [app-host, renderer]
runner: claude
complexity: 3
refinement-costs: 2.14
refinement-costs-architect: 1.05
refinement-costs-manager: 1.09
---

## Why
PLAN.md pillar 4: explicit failure reports are for failures a run cannot recover
from. The CPU lighting fallback still draws the game, but its warning reaches
`GameModel.errorMessage`: it shows as a banner and, because nothing clears it,
disables flask, paint and dig through the `errorMessage == nil` guards in
`AppleHost/GameModel.swift` for the rest of the session.

## Scope
`AppleHost/MetalRenderer.swift`: every lighting-fallback producer goes through
`reportLightingFailureOnce`, which no longer calls `onError`. It records the
first reason in a readable `lightingFallbackReason` (nil while GPU lighting
works), replacing `didReportLightingFailure`, and logs it once with `NSLog`. No
severity type or second callback.
- The headless `state` JSON (`AppleHost/Headless/HeadlessSession.swift`) reports
  that reason, since it shows the fallback today only through `errorMessage`.
- `MetalRendererTests` detects a fallback only through `errors == []`, so those
  assertions would pass silently on CPU lighting afterwards: each must also
  assert a nil reason. Update `LightingFrameRingTests` and `WitchMetalTests`,
  which expect or check the error, the same way.
- Update `docs/interfaces/host-and-input.md`.

Out of scope: other `report` calls (they mean a lost frame or a missing HUD),
the input guards, banner layout, fallback pixels.

## Acceptance
- With `failingStepForTesting = .computeEncoder`, and with
  `lightingRing.failingResourceForTesting`, `onError` is never called, the
  reason contains "CPU lighting fallback" and the frame is still drawn.
- With `onError` wired to a `GameModel` and lighting failing, `errorMessage`
  stays nil and painting and flask use still enqueue commands.
- `.renderEncoder` and `.commandBuffer` failures still reach `onError`.
- Every hosted test that used `errors == []` or an expected warning to detect
  GPU lighting now also checks the reason; `rg didReportLightingFailure` finds
  nothing.
- Headless `state` carries the reason (null with GPU lighting).
- The macOS app builds and launches muted. A fallback cannot be forced in the
  app or in `HUDRender`, so the hosted tests are the evidence for it.

## Result
Written at delivery.
