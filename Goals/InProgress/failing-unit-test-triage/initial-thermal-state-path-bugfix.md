---
id: initial-thermal-state-path-bugfix
title: Fix stale hardcoded path in InitialThermalStateTests
status: inprogress
priority: 4
track: infra
depends: []
blocked-by: []
areas: [tests-infra, sim-rules]
group: failing-unit-test-triage
---

## Why

`InitialThermalStateTests.testSetMethodsUseHookNotHardcodedLiterals` validates
that `Simulation.set` and `ResidentSimulation.set` call the
`initialThermalState(mode:)` behavior hook instead of hardcoded steam/lava
branches. The functionality is correct — all other tests in
`InitialThermalStateTests` pass. However, the test reads source files from a
hardcoded stale path `/Users/nora/Noirpx-worktrees/material-initial-values/` (a
worktree from the `material-initial-values` goal that was merged at v0.82.1).
The integration worktree is at `/Users/nora/Noirpx-worktrees/integration-main/`.
The test fails with "The file Simulation.swift couldn't be opened because there
is no such file."

## Scope

**File to change:**
- `Tests/SimulationCoreTests/InitialThermalStateTests.swift` lines 108–113:
  Update the two hardcoded paths from
  `/Users/nora/Noirpx-worktrees/material-initial-values/Sources/SimulationCore/Session/Simulation.swift`
  and
  `/Users/nora/Noirpx-worktrees/material-initial-values/Sources/SimulationCore/Session/ResidentSimulation.swift`
  to
  `/Users/nora/Noirpx-worktrees/integration-main/Sources/SimulationCore/Session/Simulation.swift`
  and
  `/Users/nora/Noirpx-worktrees/integration-main/Sources/SimulationCore/Session/ResidentSimulation.swift`.

**Do not change:**
- Test logic (the assertions about hook usage are correct)
- Production code (`Simulation.swift`, `ResidentSimulation.swift` — they already
  use the hook correctly)

## Acceptance

- `InitialThermalStateTests.testSetMethodsUseHookNotHardcodedLiterals` passes.
- All 4 tests in `InitialThermalStateTests` pass.
- Full `swift test --parallel -c release` suite is green.

## Non-Goals

- Changing the test to use a dynamic path (the hardcoded integration-main path
  is acceptable for this test's purpose).
- Refactoring how source validation tests locate files (separate infra goal).

## Result

Merge summary: Updated two hardcoded paths in `Tests/SimulationCoreTests/InitialThermalStateTests.swift` from `/Users/nora/Noirpx-worktrees/material-initial-values/...` to `/Users/nora/Noirpx-worktrees/integration-main/...`. All 4 tests in `InitialThermalStateTests` pass (verified via `swift test --filter InitialThermalStateTests -c release`).

Unverified dimensions:
- Full `swift test --parallel -c release` suite: SimulationCoreTests `CrawlerTests` (`testSpawnGenerationAtSmallWorldSize`, `testSpawnGenerationDeterministicAndValid`) fail on both branch and integration-main — pre-existing failures unrelated to this change.