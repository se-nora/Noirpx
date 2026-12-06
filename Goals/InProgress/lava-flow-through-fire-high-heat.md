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
