---
id: sanctuary-exit-failure-fail-closed
title: A failed sanctuary exit shows an error
status: planning
priority: 30
track: infra
depends: [level-request-failure-fail-closed]
blocked-by: []
areas: [app-host, simulation-worker]
---

## Why

`SimulationWorker` handles `.exitSanctuary` by raising `runGeneration` before it
knows that `CaveRun.exitSanctuary` built the next level. On failure the run
stays in the sanctuary under a new generation and nothing is shown. Found by
reading code; not observed.

## Scope

- A failed `.exitSanctuary` keeps the generation and reports through the host
  error message, the way a failed `.nextLevel` does.

## Acceptance

- A host test injects the build failure, sends one exit and sees an error
  message, an unchanged run generation and the sanctuary still usable.
