---
id: cave-run-last-tick-overflow
title: Cave Run must not trap near the last tick
status: todo
priority: 60
complexity: 2
track: infra
depends: []
blocked-by: []
areas: [creature-ai, sim-rules]
runner: claude
refinement-costs: 1.83
refinement-costs-general-purpose: 1.35
refinement-costs-manager: 0.48
---

## Why
A save whose tick is close to `UInt64.max` may load and then crash the app, because several places add to the tick with a trapping `+`. Read from code, not reproduced. Only a crafted or damaged save gets there, and there is no change in normal play. Serves PLAN.md "Architecture and invariants": the simulation reports `SimulationError.tickOverflow` instead of trapping.

## Scope
- Reproduce first: restore a Cave Run at tick `UInt64.max - 1` and advance once without creatures; then start a few ticks lower with a chasing ground creature. If decode or restore rejects such ticks, record that and limit the goal to the path timers, which streamed runs share.
- `CaveRun.advance` computes `simulation.currentTick + 1` for the character contact impulse after the simulation has advanced (near line 1007). On the last tick there is no next tick: queue nothing. The same sum in `testEnqueueMaterial` is test-only and is not part of the step.
- Path timers: `Creature.requestPath` (both sums, `abandonPauseTicks` and `replanEveryTicks`), the `replanWindowTicks` check in `Pathfinder.swift` and the classification lifetime check in `NavigationGrid.swift`. Saturate at `UInt64.max`. Subtracting elapsed ticks is ruled out: a loaded stamp later than the current tick would trap instead.
- Search the rest of the Cave Run and streamed steps for other unguarded tick sums.
- No change at ordinary ticks.
- Non-goals: save format changes, new decode limits, path behaviour.

## Acceptance
- [ ] A test advances a Cave Run without creatures from `UInt64.max - 1` to the last tick without a trap; the next advance throws `SimulationError.tickOverflow` and the tick does not move.
- [ ] A second test does the same with a chasing, path-following creature and reaches each of the four path timer sites with a sum that would overflow.
- [ ] Each test traps or fails without the fix (output quoted in the Result), or the Result says why that state cannot be reached.
- [ ] Existing replay goldens, digests and `Tests/ScenarioFingerprints/` are unchanged.
- [ ] `scripts/checks.sh <worktree> --full` passes.

## Result
Written at delivery.
