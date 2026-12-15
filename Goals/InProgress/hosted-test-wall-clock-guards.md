---
id: hosted-test-wall-clock-guards
title: Hosted tests' wall-clock waits hold on a busy machine
status: inprogress
priority: 7
complexity: 4
track: tooling
depends: []
blocked-by: []
areas: [tests-infra, app-host]
runner: claude
---

## Why

Delivery gates run at background priority, sometimes at load averages near 70,
where hosted tests run 20 to over 100 times slower than usual. A 30 s async wait
failed two gates of `world-streaming-run-hud-map` that way. The `fulfillment`
waits are 600 s (`GameModelMusicTests.swift` lines 265 and 284,
`GameModelTitleScreenTests.swift` line 1060, `LevelCompleteTransitionTests.swift`
line 578), but other waits still use their own short deadlines: for example
`pumpUntilLoaded` (30 s in `CraftingDeliveryTests.swift` line 47 and
`GameModelDisplayStateTests.swift` lines 50 and 193, 20 s in
`GameModelMusicTests.swift` line 71, 15 s in `MetalRendererTests.swift`
line 727), the 5 s waits in `LightingFrameRingTests.swift` (lines 100, 113,
475), `DrainBatchingTests.swift` line 36, `SandboxWorkerTests.swift` line 503, and
the 1 to 10 s polling loops in the audio tests. A gate that fails with machine
load costs a whole checks run (verification discipline).

## Scope

All in `AppleHostTests/`.

- One shared hang-guard limit (a single constant in a small support file in
  `AppleHostTests/`, 600 s like the existing fulfillment waits) for every wait
  that only guards against a hang; those waits use it.
- A wait that asserts a timing (debounce, cooldown, crossfade time, "nothing
  happens within N ms") stays short and carries a comment naming the timing it
  asserts.
- Do not slow a passing test: a wait returns as soon as its condition holds.
- Non-goals: unit-test (`Tests/`) waits, `scripts/hosted-test-watchdog.py`
  limits, the dig-to-exit route (`headless-dig-to-exit-timing-independent`).

## Acceptance

1. Every wall-clock deadline in `AppleHostTests` (`grep -rnE
   "addingTimeInterval|timeIntervalSinceNow|timeout:|\.wait\(timeout|deadline"
   AppleHostTests`) either uses the shared limit or carries a comment naming
   the timing it asserts; the report lists each hit with its disposition.
2. The hosted tests pass at default priority, and a wait whose event never
   fires still fails (shown locally with the shared limit lowered to a few
   seconds, not committed; failure message noted in `## Result`).
3. The hosted test run under `taskpolicy -b` with a CPU-saturating process
   alongside passes, command recorded in `## Result`.

## Result

Written at delivery.
