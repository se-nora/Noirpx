---
id: hosted-test-wall-clock-guards
title: Hosted tests' wall-clock waits hold on a busy machine
status: planning
priority: 30
track: tooling
depends: []
blocked-by: []
areas: [tests-infra, app-host]
---

## Why

Delivery gates run at background priority, sometimes at load averages near 70,
where hosted tests run 20 to over 100 times slower than usual. A 30 s async wait
failed two gates of `world-streaming-run-hud-map` that way. The `fulfillment`
waits are now 600 s, but other waits still use their own short wall-clock
deadlines, such as `pumpUntilLoaded` and the polling loops in
`GameModelTitleScreenTests`, `CraftingDeliveryTests` and
`GameModelDisplayStateTests`, and a 5 s timeout in `SandboxWorkerTests`.

## Scope

One shared hang-guard limit for hosted tests. Waits that only guard against a
hang use it; deliberate timing limits stay and say why.

## Acceptance

1. Every wall-clock deadline in `AppleHostTests` either uses the shared limit or
   carries a comment naming the timing it asserts.
2. The hosted tests pass, and a wait whose event never fires still fails.
