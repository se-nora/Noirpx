---
id: simulation-copy-shared-state
title: A copied run does not share simulation state with its original
status: planning
priority: 30
complexity: 4
track: noita
depends: []
blocked-by: []
areas: [sim-engine]
runner: claude
---

## Why

PLAN.md requires seeded reproducibility. While testing audio events, copying a
`CaveRun` (`var b = a`) and applying the same `pourFluid` and `advance` to both
made their snapshot digests diverge one tick later. `Simulation` holds
reference-typed members (`previousSnapshotCache`, `phasedScratch` /
`PhasedChunkTable`) that struct copies share. The reproduction ran without
audio attached; it has not been tried on an older base.

## Scope

- Reproduce it in a test, find the shared member that changes the result, and
  make copies independent (or make copying impossible where it is not meant).

Non-goals: simulation rules.

## Acceptance

- A test copies a run, drives both with the same inputs and gets identical
  digests every tick; it fails without the fix.
