---
id: liquid-u-tube-leveling
title: Connected water columns level out
status: todo
priority: 29
complexity: 8
runner: claude
track: sim-engine
depends: [material-velocity-pressure]
blocked-by: []
areas: [sim-engine, sim-rules]
---

## Why

Pillar 1. Water poured into one arm of a U-shaped cave stays there, because water only
moves down or sideways.

## Scope

- Move water from a higher surface to a lower surface of the same connected body, by a
  deterministic search with a fixed cell budget per tick (named constant) and a stable
  visit order. The search never crosses solids or leaves the active region.
- Transfer only when the height difference is at least 2, so equal surfaces rest.
- A body larger than the budget may level partially or slowly; it must stay deterministic.
- Bump `SaveCodec.rulesVersion`; persist nothing unless the architect shows resume
  equivalence needs it.
- Files: a new single-type file under `Sources/SimulationCore/Materials/`,
  `Simulation.swift`, `docs/interfaces/core-grid-commands.md`, tests.
- Non-goals: oil and other liquids, squirting, `ResidentSimulation`, UI, renderer.

## Acceptance

- A U-tube with 4-cell-wide arms, 40 cells tall, filled from one side: within 600 ticks
  the surfaces differ by at most 2 cells, for seeds 1-5.
- Levelled water then shows no net level change over 300 ticks.
- Separate, unconnected pools never exchange water; a frozen chunk stops transfer.
- Water count is conserved every tick; same-seed runs match every tick, and a save taken
  while levelling continues identically.
- The per-tick search never visits more cells than its budget (asserted by a counter).
- Existing liquid suites pass; the water/oil pool and Cave Run `SimBenchmark` scenes stay
  at p95 at most 8 ms in Release, with machine load reported.

## Result
