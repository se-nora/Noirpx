---
id: material-expansion-lava
title: Fix MaterialExpansionTests testLavaMovesAndCools (29999 != 299)
status: planning
priority: 19
track: infra
depends: []
blocked-by: []
areas: [tests-infra]
---

## Why

The tooling digest (runlog source, 4 occurrences) shows MaterialExpansionTests.testLavaMovesAndCools failing on integration-main: XCTAssertEqual failed, 29999 != 299. This is a game-repository material/simulation logic regression, not loop machinery.

## Scope

SimulationCore material expansion (lava) logic in the integration-main worktree. Loop machinery unchanged.

## Acceptance

- `swift test --filter MaterialExpansionTests` passes on integration-main.
- testLavaMovesAndCools expects 299 and gets 299.
- Tooling digest no longer reports MaterialExpansionTests failures.