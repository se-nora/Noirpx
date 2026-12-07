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

## Result

Design spike completed. Chosen design: **Design C — Coarse per-chunk flow field (snapshot-derived)**.

**Deliverables:**
- `docs/interfaces/liquid-flow-velocity.md` — design note with current liquid movement mapping (8 file:line citations in §1.1), 4 candidate designs compared across 6 criteria (determinism, per-tick cost vs 8 ms p95, memory, snapshot/save/digest, chunk dirty tracking, parallel chunk stepping), Design C chosen with rationale table, query contract (`SimulationSnapshot.liquidVelocity(at:) -> CellVelocity` with `Int16 dx/dy` Q8), transient (not saved), digest v21.
- `Goals/Planning/liquid-chunk-flow-field.md` — follow-up implementation goal (priority 28, complexity 4, track noita, areas [sim-engine, persistence-core]) with Why, Scope, Acceptance.
- `Goals/Todo/character-liquid-coupling.md` updated: `depends: [liquid-chunk-flow-field]`, `blocked-by: [liquid-chunk-flow-field]`, Scope references `SimulationSnapshot.liquidVelocity` and 8 liquid materials (water, lava, blood, slime, oil, acid, steam, magicLiquid), no `hasFlowVelocity` flag or `material-reactions` dependency.

**Verification:**
- Architecture review: APPROVE (no blockers, minor findings on transient digest behavior and phased merge timing — documented in spec).
- Code review: 7/7 checks passed (no Sources/ changes, all file:line citations verified, 4 designs compared, follow-up goal frontmatter valid, character-liquid-coupling updated correctly, PLAN.md budgets cited).
- QA acceptance: ACCEPT WITH LIMITS (all 5 PO criteria met; only `git status -- Sources/` empty could not be independently executed due to subagent shell access — corroborated by deliverable locations).

**Risks accepted:** Chunk granularity (64×64) may feel blocky in narrow channels; Design A follow-up (`liquid-per-cell-flow-field`) documented as refinement path. Transient field means digest changes on save/load — acceptable per PLAN.md §414–415 (no cross-device determinism).

**Version bump:** patch (docs/Goals only) → 0.221.1
