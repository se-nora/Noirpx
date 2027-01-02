---
id: material-gas-roster
title: Smoke, toxic, flammable, spore, and vapour gases
status: inprogress
priority: 50
complexity: 8
runner: claude
epic: materials
depends: [material-property-catalog, material-thermal-model]
blocked-by: []
areas: [sim-rules]
---

## Why
`steam` is the only gas, so caves have no atmosphere: no smoke to blind the player, no poison pockets, no gas explosions, no spore clouds. Noita's 19 gases are a major source of hazard and emergent fire behavior.

## Scope
Add at least six original gases: smoke (opaque, drifts, fades), toxic gas (damage over time), flammable gas (ignites into a capped flash), spore cloud (grows fungus or applies a status), acid vapour (corrodes), and an inert mist (obscures without damage). Drive rise, drift, ceiling pooling, water dissolution, condensation, dissipation lifetime, and ignition from catalog density and tags instead of the steam-only drag code.

## Acceptance
- Gases rise, spread under ceilings, and pool there instead of escaping straight up through rock. - Flammable gas ignites in a chain with a per-tick cap; toxic gas damages over time; smoke reduces visibility in the rendered capture and fades. - Gases dissolve or condense in water and have finite lifetimes. - Replay is deterministic and the gas pass respects the performance budget.
