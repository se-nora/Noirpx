---
id: explosion-cap-claims
title: Cells the explosion cap truncates stay unclaimed
status: inprogress
priority: 15
complexity: 2
track: infra
depends: [explosion-blast-shape]
blocked-by: []
areas: [sim-rules, sim-engine]
group: explosion-propagation
runner: claude
---

## Why
`applyExplosion` claims a cell in `explodedCells` before it checks the 512-cell cap
(Simulation.swift:2403-2404: `explodedCells.insert(pos)` then `blastCellCount < cellBudget`). A
cell the cap truncates is claimed yet left unchanged. Inside one pass this changes no material:
later blasts share the same exhausted counter and cannot write either. What the stray claim does
is enter `moved` (`moved.formUnion(Array(explodedCells))`, Simulation.swift:1186), so an
untouched moving cell skips its turn that tick, and the code contradicts the texts. PLAN.md (~line 899) and `docs/interfaces/materials-reactions.md` (~163-173) say a blast
claims only the cells it destroys or crumbles. The test
`testCapClaimsTruncatedCellsItLeavesUnchangedDefect` (ExplosionBlastEdgeTests.swift:~203) pins the
discrepancy until this goal.

## Scope
Preferred decision: check the cap before claiming, so truncated cells stay unclaimed and the docs
hold as written. Rewrite the test to the new behaviour and rename it. Claims affect digests: run
the replay goldens, re-record any that move with the reason stated, and bump
`SaveCodec.rulesVersion` if replay output changes. Out of scope: raising the cap, blast shape.

## Acceptance
- The renamed test asserts a truncated cell is not in `explodedCells`, and that a second
  `applyExplosion` call sharing that set with budget left (its own `blastCellCount`, as the
  painted blast has) can still change it.
- PLAN.md (~line 899), `docs/interfaces/materials-reactions.md` and the `applyExplosion` doc
  comment (Simulation.swift:~2270-2277) match the code without edits, or are corrected in the
  same change.
- The replay and phased replay checks pass.
