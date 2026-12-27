---
id: material-terrain-tiers
title: Distinct rock, soil, wood, metal, and ice tiers
status: inprogress
priority: 51
complexity: 7
track: noita
depends: [material-property-catalog]
blocked-by: []
areas: [sim-rules, worldgen]
runner: claude
---

## Why
Every wall is `solid` at hardness 90, so digging, explosions, acid, and biome palettes cannot distinguish topsoil from vault rock. Noita's terrain tiers set the difficulty curve: soft soil, sandstone, dense rock, volcanic rock, frozen rock, metal, wood, glass, and bone each respond differently.

## Scope
Add at least eight original solids and powders with distinct hardness, diggability, blast resistance, corrosion, and melt/freeze behavior: topsoil, sandstone, dense rock, volcanic rock, permafrost, coal, wood, metal, glass, and bone. Route digging, dissolution, and explosion resistance through the catalog hardness rather than the single table. Place tiers through the existing `CaveBiomeBand` density schema so `biome-roster-expansion` can reference them; do not add new biome configs here.

## Acceptance
- Digging and explosion tests show distinct outcomes for soft, mid, hard, and metal tiers. - Permafrost melts near heat while dense rock does not; wood and coal burn; acid corrodes tiers at hardness-scaled rates. - Every tier is placed deterministically by at least one existing biome band, and generation stays connected and replayable. - `solid` remains a valid fallback for un-migrated call sites; the migration is documented.

## Result
Added 9 terrain materials (topsoil, sandstone, denseRock, volcanicRock, permafrost, coal, wood, metal, glass), IDs 21-29, with distinct hardness, diggability, blast resistance, corrosion and melt/burn behaviour, placed through the existing CaveBiomeBand density schema.

- Coal and wood share SolidFuelBehavior; coal moves like sand, wood stays in place
- Save format: material IDs 0-29; rulesVersion 36
- Acid eats topsoil, sandstone, dense rock, volcanic rock, permafrost, coal and wood in any column, more slowly the harder the tier; metal and glass are acid-proof
- Showcase scenario material-terrain-tiers (136 ticks): fire melts permafrost and burns coal and wood, and acid has eaten half of the topsoil, sandstone, volcanic rock and dense rock troughs by ticks 6, 12, 35 and 128
- Placement: falling tiers (topsoil, permafrost, coal) lie on the cave floor and stay put when the simulation starts; static tiers touch rock, and a piece that later carving cuts off is removed
- Only the default bands (`CaveBiomeConfig.defaultForHeight`) list the tiers. The level biomes of `CaveBiomeRoster` list none, so no run level contains them yet; the migration is described in docs/interfaces/materials-reactions.md, "Terrain tiers"
- Release unit tests, focused suites (generation, replay, save, materials, scenarios, lighting): 1833 XCTest passed, 36 skipped, 34 Swift Testing passed; the full suite has not run on the final sources
