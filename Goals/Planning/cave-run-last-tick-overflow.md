---
id: cave-run-last-tick-overflow
title: Cave Run must not trap near the last tick
status: planning
priority: 60
complexity: 2
track: infra
depends: []
blocked-by: []
areas: [creature-ai, sim-rules]
runner: claude
---

## Why

A Cave Run save whose tick is close to `UInt64.max` may load and then crash the
app, because several places add to the tick with a trapping `+`. Found by reading
during `streamed-save-decode-mutation-test`, not reproduced. Only a crafted or
damaged save gets there today, but `streamed-creature-pathing` would make the
path timers reachable from streamed saves, whose decoder accepts every tick.

## Scope

- Reproduce first: load a Cave Run save at tick `UInt64.max - 1` and advance
  once, without creatures; then repeat a few ticks lower with a chasing ground
  creature. If the decoder rejects such ticks, record that and limit the goal to
  the path timers that streamed runs will need.
- `Sources/SimulationCore/Session/CaveRun.swift:995`: `currentTick + 1` runs
  after the simulation has advanced, so it can overflow on the step that
  completes the last tick. Line 2027 of the same file adds the same way.
- Path timers in the same folder: `Creature.swift:620` and `:632`,
  `Pathfinder.swift:71`, `NavigationGrid.swift:62`.
- Search the rest of the Cave Run step for other unguarded tick additions.
- Compare elapsed ticks, saturate, or skip work for a tick that cannot exist. No
  change at ordinary ticks.
- Non-goals: save format changes, new decode limits, path behavior.

## Acceptance

- A test advances a Cave Run without creatures from `UInt64.max - 1` to the last
  tick without a trap; the next advance throws `SimulationError.tickOverflow`.
- A second test does the same with a chasing, path-following creature and reaches
  each of the four path timer sites with a sum that would overflow.
- Each test traps or fails without the fix (output quoted in the Result), or the
  Result says why that state cannot be reached.
- Existing replay goldens, digests and `Tests/ScenarioFingerprints/` are
  unchanged.
- `scripts/merge-goal.sh --checks full` passes.

## Result

Written at delivery.
