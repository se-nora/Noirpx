---
id: stone-fireproof-char
title: Fix StoneFireproofTests testSolidAdjacentToLavaDoesNotChar ("lava" != "solid")
status: dropped
priority: 19
track: infra
depends: []
blocked-by: []
areas: [tests-infra]
---

## Why

The tooling digest (runlog source, 4 occurrences) shows StoneFireproofTests.testSolidAdjacentToLavaDoesNotChar failing on integration-main: XCTAssertEqual failed, "lava" != "solid". This is a game-repository material interaction regression (stone adjacent to lava should not char), not loop machinery.

## Scope

SimulationCore material interaction (stone + lava) in the integration-main worktree. Loop machinery unchanged.

## Acceptance

- `swift test --filter StoneFireproofTests` passes on integration-main.
- testSolidAdjacentToLavaDoesNotChar expects "solid" and gets "solid".
- Tooling digest no longer reports StoneFireproofTests failures.

## Result

Dropped as fully subsumed by existing goal `material-expansion-lava` (p19, ready, sim-rules).

Root cause: commit d708e6d "give lava and steam much longer thermal states" changed `Simulation.set()` to seed lava with heat 30000 (was 300), but did not update the interface contract (still says 300), ResidentSimulation (still uses 300), or the tests (both expect 300-based behavior). The `material-expansion-lava` goal already documents this exact bug and specifies the fix: change `Sources/SimulationCore/Session/Simulation.swift:447` from `30000` back to `300`, which makes both `MaterialExpansionTests.testLavaMovesAndCools` AND `StoneFireproofTests.testSolidAdjacentToLavaDoesNotChar` pass. No separate goal needed.