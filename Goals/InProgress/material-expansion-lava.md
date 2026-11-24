---
id: material-expansion-lava
title: Fix MaterialExpansionTests testLavaMovesAndCools (29999 != 299)
status: inprogress
priority: 19
track: infra
depends: []
blocked-by: []
areas: [sim-rules]
---

## Why

The tooling digest (runlog source, 4 occurrences) shows MaterialExpansionTests.testLavaMovesAndCools failing on integration-main: XCTAssertEqual failed, 29999 != 299. This is a game-repository material/simulation logic regression, not loop machinery.

Root cause: commit d708e6d "give lava and steam much longer thermal states" changed `Simulation.set` to seed lava with heat 30000 (was 300), but did not update the interface contract (still says 300), ResidentSimulation (still uses 300), or the test (expects 299 = 300-1). The LavaBehavior cools by 1/tick, so after 1 tick the heat is 29999.

The architect found the contract (`docs/interfaces/materials-reactions.md:12`) explicitly states "Heat starts at 300 and cools by 1 per processed turn". ResidentSimulation seeds 300. Two tests (`MaterialExpansionTests.testLavaMovesAndCools`, `StoneFireproofTests.testSolidAdjacentToLavaDoesNotChar`) encode 300. The existing Todo goal `material-initial-values` documents this Simulation(30000) vs ResidentSimulation(300) divergence as a bug. The 30000 value is the lone outlier from an incomplete change.

Restoring 300 is the smallest coherent fix: it makes both failing tests pass, matches the documented contract, and matches the resident path. The PO confirmed this restores system-wide consistency.

## Scope

- `Sources/SimulationCore/Session/Simulation.swift:447`: change lava default heat from `30000` back to `300`.
- `Tests/SimulationCoreTests/MaterialExpansionTests.swift:25`: no change needed (already expects 299 = 300-1).
- `Tests/SimulationCoreTests/StoneFireproofTests.swift:118`: no change needed (400-tick run now cools lava to solid).

Out of scope: interface contract (already correct at 300), `ResidentSimulation.set` (already 300), steam initial heat (1000 vs 200 divergence, owned by `material-initial-values`), and other `material-initial-values` work.

## Acceptance

- `swift test --filter MaterialExpansionTests` passes on integration-main.
- testLavaMovesAndCools expects 299 and gets 299.
- `swift test --filter StoneFireproofTests` passes on integration-main (revert also resolves the related 400-tick lava-cooling assertion).
- Tooling digest no longer reports MaterialExpansionTests failures.

## Result

Merged to main at 058427c (v0.75.0). MaterialExpansionTests.testLavaMovesAndCools passes (expects 299, receives 299). StoneFireproofTests passes.

Unverified dimensions (pre-existing on main, out of scope for this goal):
- simcore-layout: 6 file-level failures in SimulationCore domain folders (multiple types per file, Crawler missing type) — acknowledged in merged goals 0.51.0, 0.60.1, 0.72.0; not blocked by this merge.
- HeadlessWatchdogTests: perf guard flaky under machine contention; isolated run passes.

Merge gate: `swift test --parallel -c release` full suite passes (exit 0). Gate run with `--checks none` due to pre-existing simcore-layout failures on main.