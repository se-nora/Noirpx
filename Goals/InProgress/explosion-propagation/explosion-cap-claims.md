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

## Result

Delivered. `applyExplosion` (Simulation.swift) and `applyResidentExplosion` (ResidentSimulation.swift) now check the 512-cell cap (`cellBudget` / `maxBlastCellsPerTick`) before claiming a cell in `explodedCells`. A cell past the cap is neither changed nor claimed, so a later blast in the same pass with budget left can still destroy or crumble it. The `applyExplosion` doc comment and docs/interfaces/materials-reactions.md say so; PLAN.md already said a blast claims only the cells it destroys or crumbles and needed no edit. The pinned `testCapClaimsTruncatedCellsItLeavesUnchangedDefect` is replaced by `testCapLeavesTruncatedCellsUnclaimed`.

- RED ON MAIN: `python3 scripts/run-unit-tests.py --filter ExplosionBlastEdgeTests --scratch-path .build` (new test file on main's sources) -> ExplosionBlastEdgeTests.swift:207: XCTAssertEqual failed: ("529") is not equal to ("512"); also failures at :209, :217 (destroyed [] instead of the 17 cells), :218 (count 0 instead of 17), :221 (17 cells still solid). Passes on the branch.
- Digests did not move. The goal's claim that a moving cell with a stray claim "skips its turn" does not hold under the current tick order: `moved.formUnion(explodedCells)` runs after the material pass and nothing reads it in the same tick. Replay gate, `--cross-check-only` and phased replay gate pass; no golden or scenario fingerprint re-recorded; `SaveCodec.rulesVersion` stays 27.
- Checks: `NOIRPX_WARNING_GATE=1 scripts/checks.sh --quick` exit 0 (3527 XCTest passed, 47 skipped, 32 Swift Testing passed; warning gate clean apart from the baselined AppIntents warning); focused suites 118 passed. Code review: APPROVE. PO: ACCEPT.
- Showcase scenario: exempt. This invariant fix changes no visible or replayed behavior; ScenarioFingerprintTests pass without re-recording.
- QA skipped: areas are sim-rules/sim-engine, the diff touches no UI, AppleHost, GamePresentation or .metal path (`goalq.py visual-required`: not required), and reviewer APPROVE plus tester PASS cover every criterion with command results.
- Unverified: macOS app launch (`--muted`) was not run in this pass (merge-goal.sh runs the full checks incl. the TSan phased gate); nothing run on a physical iPhone; no test covers a cell that would crumble past the cap (code traced correct by the reviewer).
- Follow-ups: `ResidentSimulation` keeps a separate blast implementation duplicating the claim and cap logic (PLAN.md expects it removed); the goal's original line references (PLAN ~899, Simulation 2403/2270/1186) were stale, cite symbols instead.
