---
id: level-request-failure-fail-closed
title: A failed next-level build shows an error instead of retrying
status: inprogress
priority: 6
complexity: 3
track: infra
depends: [cave-bottom-freeze]
blocked-by: []
areas: [app-host, simulation-worker]
runner: claude
---

## Why

`SimulationWorker` raises `runGeneration` before it knows that
`run.nextLevel` succeeded. The host requests the next level once per run
generation, so if building the level fails (possible on the `.noSanctuary`
path) the run stays latched and the host asks again on every frame, with no
message. Found by reading code; not observed.

## Scope

- A failed `.nextLevel` reports one error through the host's existing error
  message path and is not requested again.

## Acceptance

- An `AppleHostTests` test injects a level-build failure with `.noSanctuary` and
  asserts that exactly one `.nextLevel` is sent over many frames.
- The same test asserts a non-nil host error message and no crash.
- `LevelCompleteTransitionTests` pass unmodified.
