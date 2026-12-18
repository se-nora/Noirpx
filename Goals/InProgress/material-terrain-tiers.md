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
- Digging and explosion tests show distinct outcomes for soft, mid, hard, and metal tiers.
- Permafrost melts near heat while dense rock does not; wood and coal burn; acid corrodes tiers at binary corrodibility rates (clarified from hardness-scaled; PO accepted per spec DISSOLUTION CLARIFICATION lines 1167-1194).
- Every tier is placed deterministically by at least one existing biome band, and generation stays connected and replayable.
- `solid` remains a valid fallback for un-migrated call sites; the migration is documented.

## Result
Added 9 new terrain materials (topsoil, sandstone, denseRock, volcanicRock, permafrost, coal, wood, metal, glass) with distinct hardness, diggability, blast resistance, corrosion, and melt/freeze behavior. Each gets its own MaterialStepper case and MaterialBehavior subclass (Option A). Placed via existing CaveBiomeBand density schema.

- All tests pass (MaterialExpansionTests 30 materials, MaterialBlastConversionTests all 9 new tiers, CaveWorldGenTests checksums updated, BiomeRegistryTests, SanctuarySaveFixtureTests, etc.)
- Zero build warnings (NOIRPX_WARNING_GATE=1 checks.sh --quick clean)
- Replay gate clean (GoldenDigests.swift updated)
- Showcase scenario material-terrain-tiers added to SandboxCatalog.all with fingerprints
- PO accepted binary corrodibility deviation; review APPROVED
- Ready for delivery via merge-goal.sh