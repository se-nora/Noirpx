---
id: character-paint-inventory
title: Character paint from material inventory
status: inprogress
priority: 30
complexity: 7
track: noita
depends: [sanctuary, flasks]
blocked-by: [sanctuary, flasks]
areas: [character, sim-rules]
runner: claude
group: character-controller
---

## Why

Noita's material flask/palette system lets players place collected liquids. The current hold-to-paint brush is a dev tool; the flask system (collect/pour/throw) exists but lacks a material palette UI and inventory slots. This integrates with sanctuary shop (buy spells/wands) and material discovery.

## Scope

Add material palette inventory to `CaveRun` / `FixtureCharacter`:

### Inventory
- `materialPalette: [Material: Int]` — collected liquid counts (water, lava, blood, slime, oil, acid, steam, magicLiquid, etc.)
- Max 8 slots (one per discovered liquid), each slot holds 0-99 cells
- Unlocked via `MaterialDiscovery` (presentation layer tracks discovery; simulation only stores counts)

### Actions
- **Collect**: `CaveRun.collectFluid(at:)` already exists → increments palette count
- **Pour**: New `paint(material: Material, at: CellPosition)` — places one cell of `material` from palette at cursor (within flask reach), decrements count
- **Throw**: `CaveRun.throwFlask(at:)` already exists → spills all contents

### Input
- Palette selection: number keys 1-8 (macOS) / radial menu (iOS)
- Paint: hold paint button + cursor (replaces hold-to-paint brush when palette active)

### Constraints
- Cannot paint blocking material into character body (same as `CaveRun.paint`)
- Cannot paint sanctuary wall (indestructible)
- Paint command enqueued at next tick via simulation command queue
- Palette counts are session state (not in snapshot/digest); reset on new run

### Determinism
- Paint commands through normal queue; same seed + inputs = bit-identical
- Palette state not in digest (session-only)

## Acceptance

- Material palette stores collected liquid counts (max 8 slots, 99 per slot)
- Paint places material from palette at cursor (within flask reach)
- Palette selection via number keys / radial menu
- Cannot paint into character body or sanctuary wall
- Sanctuary shop sells refill offers (integrates with `sanctuary` goal)
- Deterministic replay test passes
- No presentation-layer mutation of simulation state

## Result

Delivered the simulation-core slice: `CaveRun.materialPalette` (8 materials, 99 cells each) is filled by `collectFluid` and spent by `paintFromPalette`. Paint places one cell within flask reach on an empty target outside the character body, never `.empty` or an indestructible material, through the normal command queue on the next tick. The palette is run session state: it carries across levels like the flask and stays out of the snapshot, digest, `sessionDigest` and saves.

Not delivered here: palette selection input (character-paint-input-macos, character-paint-input-ios), sanctuary refills (sanctuary-palette-refills), HUD (character-paint-palette-hud), and accounting, persistence, the liquid set and the MaterialDiscovery gate (material-palette-accounting-and-persistence).

Known limits until then: only water, oil, acid and blood can be collected, so the 8-slot cap cannot be reached in play. Collecting again after pouring copies palette cells. Save/load clears the palette but keeps the flask. Repeated paints on one target in the same tick each spend a cell. On a tick with more than 148 commands a paint can be dropped after its cell is spent, and a collect can leave its source cell in place (the latter already true of the flask).

Evidence: MaterialPaletteTests 18 passed; `checks.sh --quick` exit 0 (2292 XCTest passed, 37 skipped; 31 Swift Testing); code review APPROVE, QA PASS with limits, product owner ACCEPT.

Unverified: anything a player sees, and app builds before delivery. No showcase scenario: no host input or scenario step reaches the palette yet, so a scenario could not show it; the input goals add one.