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
