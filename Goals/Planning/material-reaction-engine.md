---
id: material-reaction-engine
title: Core material reaction engine in simulation tick
status: planning
priority: 15
track: noita
depends: [material-property-catalog, material-thermal-model]
areas: [sim-engine, sim-rules]
---

## Why

PLAN.md pillar 1 (Living material world) lists "Reactions between materials" as missing. While `material-reaction-graph` (p52) defines the reaction data, the actual execution engine that processes reactions during the material pass — resolving A+B→C transformations, heat exchange, gas generation, pressure effects, and phase changes per cell per tick — does not exist. This is the heart of the falling-sand simulation: without it, materials only move but never chemically interact.

## Scope

- **Reaction resolver**: In `Simulation.advance`, after movement phase, iterate active cells and evaluate reactions against `MaterialReactionGraph`
  - Neighborhood check: 4-connected or 8-connected neighbors for binary reactions
  - Priority order: reactions with higher `priority` field resolve first
  - Consumption: reactant cells become `.empty` or product; RNG draw for probabilistic outcomes
  - Heat exchange: `ThermalCellState` updated per reaction enthalpy
  - Gas generation: spawn gas material in adjacent empty cells (pressure-based)
- **Reaction types** (data-driven via `MaterialReactionGraph`):
  - Binary: `A + B → C + heat` (e.g., fire + oil → fire + smoke + heat)
  - Unary: `A → B + heat` (e.g., pitch burning → fire + smoke)
  - Thermal: `A + heat → B` (e.g., ice + heat → water)
  - Pressure: `A + pressure → B` (e.g., gunpowder + pressure → explosion)
  - Phase: `A + temp → B` (handled by `phase-change-integration` but triggered here)
- **Integration**:
  - Reads `MaterialPropertyCatalog` for flammability, thermal conductivity, phase thresholds
  - Writes `ThermalCellState` for heat diffusion (separate pass)
  - Emits `ReactionEvent` for audio (`audio-material-contact`), particles, light
  - Respects `SimulationSchedule.phased` — reactions in a phase only touch cells ≥32 apart
- **Determinism**: Reaction order fixed by scan order + priority; RNG keyed by tick+cell+reactionIndex

## Acceptance

- Fire + oil adjacent → oil ignites, produces smoke, temperature rises (deterministic replay)
- Water + lava adjacent → steam generated, lava cools to rock (deterministic)
- Acid + rock → empty + gas bubbles (probabilistic, seeded)
- Gunpowder + fire → explosion (pressure wave, debris, crater)
- `PhasedScheduleTests` pass: digests identical for 1, 4, 16, 64 workers
- `SimBenchmark --incremental` regression: reaction-heavy scene within acting-cell budget
- Sandbox scenario `MaterialReactions` renders all core reactions in 1800 ticks