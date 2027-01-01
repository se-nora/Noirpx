---
id: material-liquid-roster
title: Density, viscosity, buoyancy, and a broad liquid set
status: inprogress
priority: 49
complexity: 9
runner: claude
epic: materials
depends: [material-property-catalog, material-thermal-model]
blocked-by: []
areas: [sim-rules]
---

## Why
All eight liquids behave like water except slime's every-third-tick movement and lava's single step, and layering is one special case (water displaces oil upward). Noita's 68 liquids differ in weight, flow rate, flammability, toxicity, and effect, and they stack by density.

## Scope
Make the catalog's density and viscosity columns drive liquid flow, displacement, and stratification, including buoyancy for light liquids and gases resting on water. Add at least ten original liquids spanning the weight and viscosity classes: a light flammable spirit, a heavy brine, a toxic sludge, a viscous glue or wax, a healing ichor, a freezing coolant, a swamp muck, a conductive quicksilver-like liquid, and two more with distinct reactions. Each declares flammability, corrosion, and stain tags. The healing ichor is `Material.ichor` with the healing rule of `player-healing-sources` when that goal has landed: give it its density and viscosity here, do not add a second healing liquid. It stays out of the brush and the flask.

## Acceptance
- Two liquids of different density layer in the correct order and do not swap every tick; a heavy liquid sinks through a light one; a viscous liquid moves only at its declared interval. - Every new liquid has a reaction test, a palette entry, and a documented density and viscosity. - Flooded chambers settle without runaway swaps in a long-run test. - Deterministic replay passes; the material pass stays within the existing per-tick performance budget.
