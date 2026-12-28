---
id: creature-tick-material-closure-copy
runner: claude
title: Check whether the creature tick copies the Simulation to read materials
status: planning
priority: 40
track: perf
depends: []
blocked-by: []
areas: [sim-engine]
---

## Why

The idle profile of the streamed tick (goal `streamed-tick-time-regression`)
suggested that the local `materialAt` function in
`Sources/SimulationCore/Session/CreatureTick.swift` copies the `Simulation`
value it captures, about 47k instructions per tick. This is a profile estimate
from about 1300 samples, not a measurement, and the same code runs in the cave
run.

## Scope

- Measure the cost first with two built variants and `SimBenchmark --tick-work`
  instructions per tick. Drop the goal if the difference is not material.
- If it is, read materials without copying, with no behaviour change.

## Acceptance

- The Result states the measured instructions per tick with and without the
  change on the streamed and cave scenes.
- `SimBenchmark --digest` is unchanged and no replay golden is re-recorded.
