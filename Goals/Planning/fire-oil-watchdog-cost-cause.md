---
id: fire-oil-watchdog-cost-cause
title: Find out why the fire-over-oil scenario costs 54-102 s
status: planning
priority: 45
complexity: 4
track: perf
depends: []
blocked-by: []
areas: [sim-engine]
runner: claude
---

## Why

The fire-over-oil watchdog was recorded at about 24 s CPU at 0.75.1. On the M3
development Mac the 0.75.1 code now measures 71-102 s and main (`7315cbea`)
54-72 s (`docs/fire-oil-watchdog-baseline.md`). The cause is unmeasured. It
matters for the PLAN.md scale and performance pillar. It does not block
`watchdog-load-robust-guard`.

## Scope

Measurement only, no optimization.

- Check core placement, for example one run with the test thread at
  `QOS_CLASS_USER_INTERACTIVE`.
- Check whether the oil ever stops acting after the fire is gone, and profile
  the steady-state tick once.
- Record the findings in `docs/fire-oil-watchdog-baseline.md`.

Per-cell cost fixes belong to the queued `sim-scratch-buffers` to
`sim-allocation-free-tick` chain.

## Acceptance

- The report states, with commands and numbers, what core placement changes and
  how many oil cells still act at ticks 1000 and 10 000.
- It names the dominant cost in the steady-state tick, or says it was not found.
- At most three slow runs in the pass.

## Result

Written at delivery: merge summary and unverified dimensions.
