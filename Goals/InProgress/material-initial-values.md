---
id: material-initial-values
title: Move per-material initial values into the material behavior
status: inprogress
priority: 31
track: infra
depends: []
blocked-by: []
areas: [sim-rules]
---

## Why
Editing one material currently means grepping several files, and one material's values can disagree across code paths. Initial heat is seeded in both `Simulation.set` (steam 1000, lava 30000) and `ResidentSimulation.set` (steam 200, lava 300); quench heat 200 is repeated in `LavaBehavior`, `FireBehavior`, and `FlammableBehavior`; phase thresholds 50 sit in `SteamBehavior` and `IceBehavior`; hardness, movement cadence, and ignition data live in yet other files. `material-property-catalog` will later lift a catalog over these values, so they should first have one declaration point per material.

## Scope
Make each material's behavior the authoritative place for its per-material constants. Add a behavior hook for the initial thermal state (heat and flags) and use it from both `Simulation.set` and `ResidentSimulation.set`, removing the hardcoded steam/lava seeds and the duplicated quench constants. Hoist repeated thresholds and rates into named constants on the responsible behavior (`LavaBehavior`, `SteamBehavior`, `IceBehavior`, `FireBehavior`, `FlammableBehavior`, plus hardness and movement parameters where they are still implied by shared helpers). Reconcile the Simulation vs ResidentSimulation seed divergence by either keeping explicit per-mode values with named constants and a why-comment, or unifying them and pinning the chosen values with tests. Do not move renderer palette/colors into the simulation core; only simulation-affecting values are in scope. Preserve effective behavior (no digest/rules bump) unless a divergence fix intentionally changes it, in which case bump `digestVersion`/`rulesVersion` and document it.

## Acceptance
- One material's initial heat, phase thresholds, and reaction outputs can be changed by editing only that material's behavior file. - No initial-heat or phase-threshold literal remains in `Simulation.swift` or `ResidentSimulation.swift`; the two paths seed through the same hook. - A test asserts the effective initial thermal state and hardness for every material in both Simulation and ResidentSimulation. - Existing material, reaction, replay, and digest tests pass; any intentional behavior change is called out in the result with the bump. - `swift test` green.
