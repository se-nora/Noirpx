---
id: idle-cave-bench-perf
title: Fix IdleCaveBenchTests p95 tick performance (folded into headless-watchdog-perf)
status: dropped
priority: 19
track: infra
depends: []
blocked-by: []
areas: [tests-infra]
---

## Why

The tooling digest reported `IdleCaveBenchTests.testIdleCavePerformance`
failing on `integration-main` (p95 tick 19,834 µs against an 8,000 µs budget).

## Scope

Folded into `headless-watchdog-perf`. That goal makes both
`HeadlessWatchdogTests` and `IdleCaveBenchTests` contention-proof in the CI
gate, so the idle-cave p95 budget is covered by the same change and this
separate goal is obsolete.

## Acceptance

- Superseded by `headless-watchdog-perf` acceptance.

## Result

Dropped during the 2026-11-24 refinement pass: standalone Release measures the
idle-cave p95 at 1.34 ms (well under the 8 ms budget); the reported failure was
wall-clock inflation under `swift test --parallel -c release` contention, which
`headless-watchdog-perf` now fixes for both test classes.
