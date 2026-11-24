---
id: stone-fireproof-char
title: Fix StoneFireproofTests testSolidAdjacentToLavaDoesNotChar ("lava" != "solid")
status: planning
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