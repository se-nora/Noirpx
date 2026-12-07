---
id: full-gate-test-host-hang
title: Full checks fail fast when the Release test host never connects
status: planning
priority: 8
track: infra
depends: []
blocked-by: []
areas: [tooling]
runner: claude
---

## Why

Delivery of `run-load-transition` (2026-12-07) failed twice at the
`scripts/checks.sh --full` step
`xcodebuild ... -configuration Release ... test -only-testing:AppleHostTests/MetalRendererTests`
with "The test runner hung before establishing connection" after about 340 s,
and no test executed. The step passed on 2026-12-05 and 2026-12-06. A gate that
hangs for six minutes and gives no cause blocks every full-tier merge.

## Scope

- Reproduce on clean `main`. Find the cause: a stray dialog, a parallel
  xcodebuild, or a macOS privacy (TCC) prompt. The save folder is an unlikely
  source: the scheme's Test action points it at `.build/test-saves`.
- Make `checks.sh` detect the hang and fail fast with a clear message and
  the likely fix, instead of waiting for the xcodebuild timeout.
- Out of scope: MetalRenderer behaviour itself.

## Acceptance

- A draft for the refinement pass: on a clean `main` the step passes, or
  fails within a bounded time with a message that names the cause; the cause is
  recorded in README's build/test section.

## Result

Written at delivery.
