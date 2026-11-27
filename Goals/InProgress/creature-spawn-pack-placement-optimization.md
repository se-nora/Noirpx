---
id: creature-spawn-pack-placement-optimization
title: CreatureSpawn pack placement optimization (reintegrate 552548e0ac)
status: inprogress
priority: 20
track: noita
depends: []
blocked-by: []
areas: [sim-rules]
---

## Why

Commit 552548e0ac ("CreatureSpawn: optimize pack placement loops (local change)") was a direct commit on `main` that optimized the `tryPlacePack` function in `Sources/SimulationCore/Session/CreatureSpawn.swift`. The optimization replaced nested `ClosedRange` loops (`-ring...ring`) with simple `while` loops and hoisted invariant computations to local variables, reducing Swift generic metadata overhead and closure captures. It was reverted by goal `revert-creature-spawn-direct-commit` because it bypassed the integration process (no goal, no review, no version bump). The optimization itself is still desirable — unit tests show CPU at 100% from long-running creature spawn processes — but it must be reintegrated through the proper goal cycle: architect → review → implement → test → QA → acceptance → `merge-goal.sh`.

## Scope

Re-apply the optimization from 552548e0ac to `Sources/SimulationCore/Session/CreatureSpawn.swift` via the normal goal flow:

1. **Architect pass**: Produce a technical spec confirming the optimization preserves deterministic behavior, covers edge cases (max ring limit, exclusion zones, floor/body checks, spawn rules, distance checks), and identifies any test gaps.
2. **Review pass**: Independent review of the spec for correctness and scope.
3. **Implementation pass**: Apply the optimization in a feature branch worktree (`agent/creature-spawn-pack-placement-optimization`), add focused tests for deterministic replay and boundary conditions.
4. **Test pass**: Run project checks; add benchmarks if helpful.
5. **QA pass**: Verify acceptance criteria.
6. **Acceptance & merge**: `merge-goal.sh` with minor `MARKETING_VERSION` bump (app sources changed).

Do not edit `main` directly. Do not bump `MARKETING_VERSION` in the feature branch.

## Acceptance

- `tryPlacePack` uses simple integer `while` loops only (no `ClosedRange`/`...` ranges)
- Invariant values (leader position, species dimensions, layout bounds, exclusion zones, liquid kind, spawn rules) are hoisted to locals before the loop
- Exclusion zone checks use indexed `while` loop over a local array copy
- Floor, body, rules, distance, and fall-limit checks are inlined in the loop (no extra function calls per iteration)
- Deterministic replay verified: same seed produces identical spawns before and after
- Unit tests pass (existing + any new focused tests)
- `merge-goal.sh` merges cleanly with minor version bump (e.g., 0.98.0 → 0.99.0)
- `goalq validate` passes on `main` after merge