---
id: run-start-stage-progress
title: Feed generation stages to the run-start loading screen
status: planning
priority: 35
complexity: 3
track: noita
depends: []
blocked-by: []
areas: [app-host, simulation-worker]
runner: claude
---

## Why

The run-start loading screen appears to receive no generation stages, so it
cannot show how far the build is. PLAN.md pillar 6.

## Scope

From reading the code, not from a run: `GameModel` registers a callback with
`SimulationWorker.setProgressCallback`, but `CaveRunSession.progressCallback`
(`AppleHost/SimulationWorker.swift`) is never assigned, so `CaveRun.init` gets
`nil` from restart, new run and boss-arena start. Only `.error` stages reach the
screen. Confirm that first, then hand the worker's callback to the session.
Out of scope: level builds between levels (`level-build-indicator`).

## Acceptance

- A host test that starts a run observes the generation stages in order, and
  fails on the current code.
- A headless run start still reaches `loaded`.

## Result

Not started.
