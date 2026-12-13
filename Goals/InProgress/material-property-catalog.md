---
id: material-property-catalog
title: Data-driven material properties replace per-material switches
status: inprogress
priority: 44
complexity: 8
runner: claude
track: noita
depends: [material-reactions]
blocked-by: []
areas: [sim-rules]
---

## Why
Adding one material today means editing six switches in `MaterialBehavior` and a palette entry, and each behavior re-implements movement, heat, and hardness in code. Noita reaches its breadth because a material is mostly data: phase, density, viscosity, hardness, ignition, melting/freezing/boiling points, corrodibility, solubility, conductivity, stain effect, and tags. Noirpx has no table to extend.

## Scope
Add a `MaterialProperties` catalog keyed by `Material` holding phase (empty, static, powder, liquid, gas, energy), density, viscosity in ticks per step, hardness, ignition and burnout, melting/freezing/boiling points, corrodibility, solubility, conductivity, diggability, stain effect, and tags. Drive the existing dispatch from the catalog (one lookup or generated switch), delete the duplicated per-method switches, and migrate all 15 simulated materials with byte-identical behavior. Keep movement and reaction steppers in their own files so later goals add behavior without another switch.

## Acceptance
- Existing material, reaction, digest, and replay tests pass unchanged after migration. - No per-material `switch` remains outside the catalog and the behavior factory. - Adding a material is one enum case, one catalog row, and one palette entry (plus a new stepper only when its behavior is genuinely new). - A catalog test enumerates every `Material` case and asserts a row exists, ids are stable, and numeric fields are in range.

## Result
SimulationCore material definitions come from one `MaterialProperties` catalog (Materials/MaterialCatalog.swift, MaterialProperties.swift, MaterialPhase.swift, MaterialStepper.swift): one row per material for all 21 materials, raw values 0-20 unchanged.
The MaterialBehavior dispatch switches, the Material property switches, AcidBehavior.dissolves, the duplicated blast-conversion switch in Simulation and ResidentSimulation, MaterialContact.isActor/canBurn and the hardness, isPowder, ignitionThreshold and burnoutAge overrides read the catalog; one exhaustive stepper switch is the behaviour factory.
Inside SimulationCore a new material is one enum case and one catalog row: a probe case without a row fails the build at the catalog switch, with a row it builds.
docs/interfaces/materials-reactions.md has a "Material catalog" section listing each field as consumed or declared.
Behaviour is unchanged: SimBenchmark --digest and --phased digests equal the pre-change baseline on every scene; existing tests, golden digests and scenario fingerprints are unmodified. MaterialBlastConversionTests pins per-material blast conversion with counts recorded on pre-change sources. Allocations per tick are at or below baseline on every scene.
`scripts/checks.sh --quick` exits 0 (xctest 2730 passed, 42 skipped; swift-testing 31 passed; warning gate 0). Reviews approved; QA ran and passed with the unverified items below.
Showcase exempt: pure refactor, digests identical. Visual check not required: no presentation, renderer or host code changed.
Unverified:
- Gated app builds (NOIRPX_WARNING_GATE=1 checks.sh --quick) were not run in this pass; merge-goal.sh runs them. The macOS Release build and muted launch ran at 93e93558, not on the final commit. iOS was not built.
- Tick time: 19 of 20 scan and phased rows are within 10% of baseline (median delta -6.4%). cave_run_512x256 phased W4 measured +10.2% with 56-68% run-to-run spread on a shared loaded machine, so the 10% limit is not shown met for that row. Four cave scenes were timed in scan mode only, at 93e93558. No number here is iPhone evidence.
- Per-material switches remain outside the catalog: GamePresentation (follow-up material-presentation-catalog), creature, warden and run damage (material-damage-table), MaterialVelocityResolver and SaveCodec motion bounds (material-motion-profiles), and MaterialContact.classify, SteamBehavior drag intervals, worldgen and explosion material rules (no follow-up).
- Density, solubility, conductivity and stain effect are declared in every row but read by no rule.
