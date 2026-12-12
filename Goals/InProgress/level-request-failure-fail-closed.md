---
id: level-request-failure-fail-closed
title: A failed next-level build shows an error instead of retrying
status: inprogress
priority: 7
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

## Result

A next level that fails to build keeps the run generation, so the host asks
once, shows "Next level failed. Start a new run." and opens the debug panel.
New Run, Restart and other run starts clear that message and no other.

No showcase scenario: the change only affects the host path for a failed level
build. The sandbox path never requests a next level, so no scenario can show it.
Coverage is in `AppleHostTests/LevelBuildFailureTests`.

Unverified: the message on screen (the failure needs a test-only injection), a
real build failure, iPhone, narrow-screen panel width, and clearing the message
on save load or scenario start. The regression test
was shown to fail with the previous `.nextLevel` logic restored on the branch,
not on a `main` checkout. A renderer error and this message can overwrite each
other.
