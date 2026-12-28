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
Added nine terrain materials: topsoil, sandstone, dense rock, volcanic rock, permafrost, coal, wood, metal and glass. They differ in how they respond to digging, explosions, acid and heat. They are not in any run level yet: you can see them only in the sandbox scene "Material Terrain Tiers".

- Digging: the small worm digs topsoil, coal, permafrost and wood. The large worm also digs sandstone and volcanic rock. Neither digs dense rock, glass or metal.
- Explosions: in the test blast, topsoil lost the most, then sandstone, then dense rock. Metal and glass lost nothing.
- Heat: permafrost melts to water beside fire, and dense rock does not. Coal and wood catch fire and burn away.
- Acid: the harder the material, the slower it dissolves. Metal and glass are acid-proof.
- Sound: sandstone, dense rock, volcanic rock, wood, metal and glass muffle sound like other rigid walls, while topsoil, coal and permafrost do not, like other loose material. Acid sizzles on the seven materials it can dissolve.
- Placement: the default cave bands place all nine, and the same seed gives the same cave. The eight level biomes list none of them, so their rock is still `solid`. How to add them is described in docs/interfaces/materials-reactions.md, "Terrain tiers".
- Saves: runs saved before this version no longer load, because the simulation rules changed (rules version 36).

Known limits:
- Bone was in the scope list but is unchanged. It already existed as creature remains, and no cave band places it.
- The Digging Bolt spell flies through all nine materials, metal included. Follow-up: digging-bolt-terrain-tiers, to land before the materials enter run levels.
- The core's hand-dig action removes any of the nine, metal included. No key or button triggers it yet.
- Topsoil, dense rock and volcanic rock are very hard to tell from the background where there is little light.
- Follow-up level-biome-terrain-tiers puts the materials, and bone, into the run levels.

Checks: after the last update from main, the quick check run passed with 5162 XCTest tests (56 skipped), 67 Swift Testing tests and no warnings. The sound change came after that run; its four app test classes passed (70 tests). The slow generation and replay suites passed before that update, and were not run again by hand. The Release macOS app built and the sandbox scene was viewed in it, also before the update.

Not verified: how the materials look in a generated cave, how explosions on them look in the app, how any of the sounds are heard, and anything on a physical iPhone, including performance. Explosions and cave placement are covered by tests only.
