---
id: published-bundle-task-retention
title: Queued publish tasks stop holding every bundle and the model
status: planning
priority: 25
track: tooling
depends: []
blocked-by: []
areas: [app-host, tests-infra]
---

## Why

`GameModel` starts a main-actor task for every bundle the simulation worker
publishes, and each task holds the whole bundle and a strong reference to the
model until the main actor runs it. The app runs them every frame. A hosted test
that pumps the worker without yielding does not: with an app-sized viewport one
dig-to-exit test reached 7 GB and its host was killed in a delivery gate of
`world-streaming-run-hud-map`. That test now yields between ticks; the next long
synchronous test with a viewport would hit the same growth.

## Scope

Change what a publish queues on the main actor, without changing what the
renderer, audio and HUD receive.

## Acceptance

1. A hosted test that pumps several hundred ticks with an app-sized viewport and
   never yields keeps a bounded number of bundles alive.
2. A `GameModel` nothing else references is freed while publish tasks are still
   queued.
3. Camera events still reach the renderer in publish order, and the hosted tests
   pass.
