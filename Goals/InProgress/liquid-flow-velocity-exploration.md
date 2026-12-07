---
id: liquid-flow-velocity-exploration
title: Explore a liquid flow-velocity field for the simulation
status: inprogress
priority: 29
complexity: 4
track: noita
depends: []
blocked-by: []
areas: [docs]
runner: claude, opencode
---

## Why

Noita-like liquids push the player and objects along their current. The
`character-liquid-coupling` goal assumes a `Simulation.liquidVelocity(at:)`
query and a `Material.hasFlowVelocity` flag that `material-reactions` was
expected to provide, but neither exists on `main`: the simulation moves liquid
cells without exposing a flow direction or speed anywhere a consumer can read.
This goal finds out how that missing functionality should be built before any
goal depends on it.

## Scope

A design spike; no app-source changes land in this goal.

- Map what the liquid step does today in `SimulationCore` (how liquid cells
  move, what per-cell state exists, including the velocity/pressure state from
  `material-velocity-pressure` and what `material-horizontal-velocity` plans to
  add) and where a flow velocity could be derived.
- Compare at least three candidate designs, for example: derive flow from the
  per-tick cell moves (displacement accumulated per chunk/cell), store an
  explicit per-cell velocity for liquids, or compute a coarse per-chunk flow
  field from the published snapshot. For each: determinism under the fixed
  tick and seeded replay, per-tick cost against the PLAN.md performance budget,
  memory, snapshot/save/digest impact, and interaction with chunk dirty
  tracking and parallel chunk stepping.
- Pick one, define the read-only query contract consumers use (character,
  rigid bodies, creatures, audio), and say which layer owns it.
- Write the follow-up implementation goal(s) as `Goals/Planning/<id>.md`
  files, and update `character-liquid-coupling` so its Scope and `depends`
  point at them instead of `material-reactions`.

Out of scope: implementing the field, tuning character push forces.

## Acceptance

- A design note in `docs/` describes current liquid movement, the compared
  candidates with their determinism, cost, and snapshot/save trade-offs, the
  chosen design, and the query contract.
- One or more follow-up goals exist in `Goals/Planning/` that implement the
  chosen design, each with Why, Scope, a first cut at Acceptance, `priority`
  and `areas`.
- `character-liquid-coupling` depends on the implementing follow-up goal(s)
  and no longer claims `material-reactions` provides the query.
- If the spike concludes a flow field is not worth its cost, the note says so
  and `character-liquid-coupling` is dropped with that reason in the same
  merge.
