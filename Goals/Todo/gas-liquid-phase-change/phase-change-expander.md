---
id: phase-change-expander
title: Core expansion/contraction logic for liquid↔gas phase changes
status: todo
priority: 50
complexity: 5
epic: materials
depends: [material-property-catalog]
blocked-by: []
areas: [sim-rules]
runner: claude
group: gas-liquid-phase-change
---

## Why

When the phase machine (material-thermal-model) converts liquid→gas or gas→liquid, the spatial expansion/contraction must happen in the same tick to match Noita's frame-perfect feel. A single stateless service owns this logic so it's reusable, testable, and independent of the phase machine's threshold decisions.

## Scope

Add `PhaseChangeExpander.swift` and `PhaseChangeDetector.swift` in `Sources/SimulationCore/Materials/`.

**PhaseChangeExpander** (stateless):
- `expandLiquidToGas(source, liquidMaterial, gasMaterial, K, maxEvents, canVisit, materialAt, thermalAt, rng, moved, bounds)` → MaterialAction
  - Spawns K gas cells into empty/displaceable neighbors (8-direction deterministic order, rotated by source.x & 7)
  - Source becomes gas; all written cells marked `moved` (no double-update)
  - Never writes into solids (.solid, .sanctuaryWall, .crystal)
  - Displaceable gases: hardness == 0 (steam, fire)
- `contractGasToLiquid(source, gasMaterial, liquidMaterial, K, canVisit, materialAt, thermalAt, rng, moved, bounds)` → MaterialAction
  - Requires K-1 adjacent gas neighbors; if fewer, aborts (deferred to next tick)
  - Source becomes liquid; K-1 neighbors become empty; all marked `moved`
  - Deterministic neighbor order (no RNG)

**PhaseChangeDetector** (inline/static):
- Classifies oldMaterial → newMaterial into: `liquidToGas(liquid, gas, K)`, `gasToLiquid(gas, liquid, K)`, `none`
- K comes from `MaterialProperties.expansionFactor` (catalog)

**Tests** (`Tests/SimulationCoreTests/PhaseChangeTests.swift`):
- `testWaterBoilExpandsTo3Steam` — water at boil → 3 steam (source + 2 neighbors) in 1 tick; digest matches golden
- `testSteamCondenseCollapses3To1` — 3 adjacent steam → 1 water + 2 empty
- `testExpansionRespectsSolids` — expansion blocked by solid/sanctuaryWall/crystal
- `testExpansionCapPerTick` — 100 simultaneous boils; only 64 expansions (global cap)
- `testContractionDeferredWhenNeighborsMissing` — 1 steam condenses → stays steam (needs 2 neighbors for K=3)
- `testDeterministicDigestAcrossSeeds` — two runs on each of 5 seeds, in a small hand-built world → identical digest at tick 100
- `testExpansionOrderRotation` — water at (0,0) vs (1,0) expand into different neighbor sets

## Acceptance

- PhaseChangeExpander compiles, all 7 tests pass
- No Thermal/Reactions regression (swift test --filter Thermal/Reactions green)
- Deterministic replay verified: identical seed → identical digest at every tick
- Per-tick cap enforced (default 64 events/tick)
- Solids never overwritten

## Evidence Required

- PhaseChangeTests.swift with 7 tests green
- swift test --filter Thermal/Reactions green
- Digest equality of two runs on each of the 5 seeds at tick 100