---
id: phase-change-integration
title: Integrate PhaseChangeExpander into Simulation.advance with per-tick cap
status: todo
priority: 50
complexity: 7
epic: materials
depends: [phase-change-expander, material-thermal-model]
blocked-by: []
areas: [sim-rules]
runner: claude
group: gas-liquid-phase-change
---

## Why

The phase machine (material-thermal-model) will emit phase change decisions during the material pass. PhaseChangeExpander must be called at the right moment — after the phase decision, before the tick publishes — so expansion/contraction happens in the same tick. A global per-tick cap bounds worst-case work.

## Scope

In `Sources/SimulationCore/Session/Simulation.swift`:

1. Add `private var phaseChangeEventsThisTick: UInt16 = 0` in `Simulation` (reset at start of `advance()`).
2. After the phase machine resolves a cell's new material (inside material pass), call:
   ```swift
   if let phaseChange = PhaseChangeDetector.detect(
       source: position,
       oldMaterial: cellMaterial,
       newMaterial: resolvedMaterial,
       thermal: thermalAt(position)
   ) {
       let action = PhaseChangeExpander.resolve(
           phaseChange,
           expansionFactor: catalog[oldMaterial].expansionFactor, // liquid for boil, gas for condense
           maxEventsPerTick: catalog[oldMaterial].maxPhaseChangeEventsPerTick ?? 64,
           canVisit: { ... },
           materialAt: { ... },
           thermalAt: { ... },
           rng: { self.rng.nextBool() },
           moved: &movedTracker,
           worldBounds: -1_000_000...1_000_000
       )
       // Merge action.writes, action.moved, action.thermalWrites into cell's MaterialAction
   }
   ```
3. Increment `phaseChangeEventsThisTick` per expansion/contraction event; when >= cap, remaining phase changes that tick become 1:1 (no expansion/contraction).
4. Ensure `movedTracker` (already exists for double-update prevention) includes all spawned/consumed cells immediately.

**Integration contract with material-thermal-model:**
- Phase machine runs as a pre-resolution step that produces `resolvedMaterial` for each cell.
- `PhaseChangeDetector` compares `oldMaterial` vs `resolvedMaterial` to classify the phase change.
- If phase machine design differs (e.g., returns event struct), adapter in `Simulation.advance` translates.

## Acceptance

- Simulation.advance integrates PhaseChangeExpander without breaking existing material pass
- Per-tick cap (default 64) enforced globally; excess phase changes become 1:1
- All existing SimulationCoreTests green
- No new allocations in hot path (MaterialAction uses inline arrays)
- Chunk boundaries respected: `canVisit` returns false for frozen/out-of-bounds chunks

## Evidence Required

- swift test --parallel green (default tier)
- swift test --filter Thermal/Reactions green
- Manual: paint water, heat with lava → observe ≥2 steam cells appear instantly
- Benchmark: SimBenchmark p95 tick time within 8 ms budget