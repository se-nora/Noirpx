---
id: material-roster-breadth
title: Reach a broad, documented material set across every biome
status: todo
priority: 59
complexity: 7
epic: materials
depends: [material-property-catalog, material-thermal-model, material-liquid-roster, material-gas-roster, material-terrain-tiers, material-reaction-graph, material-stains-and-coatings, material-ingestion-effects, material-alchemy-shift, material-electricity, material-teleport-polymorph, material-visual-states]
blocked-by: []
areas: [sim-rules, docs-interfaces]
runner: claude
---

## Why
The individual goals only pay off if the palette is broad enough that each biome, hazard, and flask choice reads differently. This goal sets and verifies the breadth target so the work does not stop at a handful of reskinned liquids.

## Scope
Fill the roster to at least 48 materials, from 15 simulated today: at least 12 liquids, 8 gases, 20 solids and powders, and 4 reactive or energy materials beyond fire. Give every material a distinct property profile so no two are palette-only reskins, and give every biome at least six materials with no two biomes sharing an identical set. Document the catalog, property matrix, and biome coverage in `docs/interfaces/materials-catalog.md`. This goal adds definitions and tuning, not new mechanics.

## Acceptance
- At least 48 simulated materials exist with the required per-phase counts. - No two materials share an identical property profile, and every biome's material set differs from the others. - `docs/interfaces/materials-catalog.md` lists ids, properties, reactions, and biome placement. - A fixed-seed capture gallery shows every material, and deterministic replays pass for each biome. - No material name, look, or reaction is copied from Noita; all are original.
