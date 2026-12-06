---
id: lava-flow-through-fire-high-heat
title: Lava flows through fire, starts at heat 30000, and cools much slower
status: inprogress
priority: 2
track: noita
complexity: 5
runner: claude
depends: []
blocked-by: []
areas: [sim-rules, materials]
---

## Why

Lava currently cannot flow through existing fire cells (it only creates fire in empty neighbors), starts at heat 300, and cools at 1/tick. In Noita, lava is a persistent, extremely hot hazard that flows through fire and stays molten for a long time. The current behavior makes lava solidify too quickly (300 ticks) and blocks on fire, which breaks fire/lava interactions.

## Scope

- `Sources/SimulationCore/Materials/LavaBehavior.swift`:
  - Change `initialThermalState` to seed lava with `heat: 30000` instead of `300`.
  - Change `coolingRate` from `1` to a much smaller value (e.g. `0` or a fractional rate). Since `coolingRate` is `UInt16`, consider making lava cool only when below a threshold, or reduce cooling to happen every N ticks. Simplest: keep `coolingRate` as `UInt16` but cool only when `heat` is divisible by some interval, or change the cooling logic to cool slower (e.g. cool by 1 every 100 ticks). Alternative: make cooling rate 0 and instead cool based on contact with cold materials. The goal is: lava should stay molten for thousands of ticks, not 300.
  - Allow lava to flow through `.fire` cells: in `destinations`, treat `.fire` as a valid destination (like empty), or in `resolve`, allow lava to displace fire. Lava should flow into fire cells and the fire should be consumed/replaced.
- Update `Sources/SimulationCore/Session/Simulation.swift` if it seeds lava heat separately from `LavaBehavior.initialThermalState`.
- Update interface contract `docs/interfaces/materials-reactions.md` to reflect the new lava heat (30000) and slower cooling.

## Acceptance

- Lava seeded at heat 30000 (both `Simulation.set` and `ResidentSimulation` paths).
- Lava remains molten (heat > 0) for at least 10000 ticks when isolated (no water contact).
- Lava flows into adjacent `.fire` cells (fire is displaced or consumed).
- All existing lava tests updated and passing: `swift test --filter Lava` and `swift test --filter MaterialExpansion`.
- `swift test --parallel -c release` full suite passes.
- New test: lava flows through fire cell. New test: lava with heat 30000 cools slower than 1/tick.

## Result

Lava now seeds at heat 30000 in both seed modes (`LavaBehavior.initialHeat`), cools 1 heat per 4 processed turns (phase counter in `ThermalCellState.burnElapsed`, which travels with the cell and is in the digest and saves; heat-1 lava hardens in 4 turns), and moves into `.fire` cells (down, diagonal, sideways), consuming the fire and keeping the lava cell. `SaveCodec.rulesVersion` 15 -> 16, documented in `materials-reactions.md`, `save-format.md` and `world-streaming.md`. No production code outside `LavaBehavior.swift` and the rules version changed.

Tests: new `LavaFlowTests` (8) and a phased reach test; updated MaterialExpansion, InitialThermalState, StoneFireproof, SaveCodec and StreamedWorldContentBudget expectations. `lava-meets-water` was retuned (durationTicks 370, player moved to x=110 because molten lava now spills and burned the player, assertions changed to a stone crust at y=23 plus molten lava above); `creatures-lava-trench` unchanged. New showcase scenario `lava-through-fire` (E1 = tick 3, E2 = tick 108, durationTicks 138) with `testLavaPoursThroughTheBurningFireColumn`; rendered to `.goal/showcase/lava-through-fire.mp4`.

Evidence: `scripts/checks.sh --quick` xctest 1785 passed / 31 swift-testing passed; `swift test --filter SandboxScenariosTests` 50 tests, 0 failures; focused LavaFlow/MaterialExpansion/InitialThermalState/StoneFireproof/SaveCodec/PhasedScheduleBoundary suites pass in release; `scripts/replay-gate.sh` all 8 gated tests pass (no golden digest changed); `SimBenchmark --streaming` STREAMING_RESULT PASS, ACTING_CELLS=225/256; Release xcodebuild succeeded and the app stayed alive 10 s, then the launched PID was stopped and verified exited. Code review APPROVE.

QA skipped: no qa area, no AppleHost/Xcode/GamePresentation/.metal path in the diff, and reviewer APPROVE plus tester PASS cover every criterion.

Unverified: `swift test --parallel -c release` full suite is the delivery check run by merge-goal.sh; no visual or window-content check (not required for this goal); the showcase MP4 content was not watched; generated cave lava now stays molten and keeps spawning fire (streaming acting-cell peak 225/256, the exact growth ratio was not recomputed, so the "at most 2 times" wording in world-streaming.md is an upper bound, not a measurement); cave/biome lava balance and persistent-lava lighting cost are out of scope follow-ups. Reviewer minors deferred: PhasedScheduleBoundary lava test asserts reach only, not an explicit fire->lava cell; no ResidentSimulation lava-into-fire test.
