---
id: sanctuary-exit-failure-fail-closed
title: A failed sanctuary exit shows an error
status: planning
priority: 30
track: infra
depends: [level-request-failure-fail-closed, host-error-visible]
blocked-by: []
areas: [app-host, simulation-worker]
---

## Why

`SimulationWorker` handles `.exitSanctuary` by raising `runGeneration` before it
knows that `CaveRun.exitSanctuary` built the next level. On failure the run
stays in the sanctuary under a new generation and nothing is shown. Found by
reading code; not observed.

The cave branch of `.loadRun` has the same pattern: it raises `runGeneration`
before decoding the save, so after a failed next-level build a failed load
followed by resume requests the level once more and shows the same error once
more (no loop). Found in review of level-request-failure-fail-closed; not
observed.

## Scope

- A failed `.exitSanctuary` keeps the generation and reports through the host
  error message, the way a failed `.nextLevel` does.

## Acceptance

- A host test injects the build failure, sends one exit and sees an error
  message, an unchanged run generation and the sanctuary still usable.
- A host test fails a next-level build, then fails a cave `.loadRun`, resumes,
  and sees no extra `.nextLevel` request and an unchanged run generation.
