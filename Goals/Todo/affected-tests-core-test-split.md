---
id: affected-tests-core-test-split
title: Split the core tests that need only the core and persistence
status: todo
priority: 6
epic: tooling
depends: [affected-tests-merge-gate, swiftpm-run-world-grouping]
blocked-by: []
areas: [tests-infra, sim-engine, tooling]
runner: claude
complexity: 5
---

## Why

The merge gate can leave out a unit test target that nothing in a change reaches, but `SimulationCoreTests` depends on
`GamePresentation`, `InputAdapters` and `SimBenchmark`, so a change to any of them runs all of it. Only 79 of its 326
files import one of those three (counted 2027-01-02).

## Scope

Move the `SimulationCoreTests` files that need only `SimulationCore` and `GamePersistence` to a test target of their own
that depends on just those, so that a change outside them can leave the target out. Update the selection in
`scripts/affected-checks.py`, its table of declared reads and its self-test for the new target, and the skip list and
docs that name moved files.

Out of scope: changing, dropping or renaming a test.

## Acceptance

- Every test runs exactly once and keeps its name; the test inventory passes.
- The total number of XCTest and of Swift Testing tests is unchanged.
- The selection covers the new target, and the self-test of `affected-checks.py` shows that a change outside what the
  target depends on leaves it out.
