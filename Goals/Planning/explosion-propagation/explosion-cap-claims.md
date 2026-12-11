---
id: explosion-cap-claims
title: Settle whether cells past the blast cell cap are claimed
status: planning
priority: 15
complexity: 1
track: infra
depends: [explosion-blast-shape]
blocked-by: []
areas: [sim-rules]
group: explosion-propagation
runner: claude
---

## Why

The apply pass of `Simulation.applyExplosion` inserts a cell into `explodedCells` (`Simulation.swift:2364`) before it checks the destroyed cell cap (line 2365). Cells past the cap are therefore claimed and marked moved but left unchanged, while `PLAN.md:728-729` says a blast "claims only the cells it destroys or crumbles". Materials are not affected, since later blasts of the pass share the same exhausted counter. `testCapClaimsTruncatedCellsItLeavesUnchangedDefect` in `ExplosionBlastEdgeTests.swift` pins the current behavior.

## Scope

Either move the cap check before the claim (`Simulation.swift:2364-2365`) so truncated cells stay unclaimed, or reword to the current behavior the three texts that say otherwise: `PLAN.md:728-729`, the claims paragraph of the `applyExplosion` doc comment above `Simulation.swift:2250`, and the explosions contract in `docs/interfaces/materials-reactions.md:83-88`. Keep the three texts and the code in agreement.

## Acceptance

- The code, `PLAN.md`, the doc comment and the interface contract say the same about cells past the cap.
- `testCapClaimsTruncatedCellsItLeavesUnchangedDefect` is renamed or flipped to match the decision.

## Result
