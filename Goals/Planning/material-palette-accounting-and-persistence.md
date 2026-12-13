---
id: material-palette-accounting-and-persistence
title: One owner for every collected liquid cell
status: planning
priority: 38
complexity: 6
track: noita
depends: [character-paint-inventory]
blocked-by: [nora-decision-palette-vs-flask]
areas: [character, sim-rules, persistence-core]
runner: claude
---

## Why
PLAN.md pillar 2 (the player character and its tools). `CaveRun.collectFluid` (`Sources/SimulationCore/Session/CaveRun.swift`, line 1670) adds a collected cell to both the flask and `materialPalette`, while `pourFluid` takes it from the flask only. Collect, pour back, collect again therefore copies a palette cell each round (up to 99). The flask is saved (`SaveCodec` run state, `flaskContents`) and the palette is not (docs/interfaces/save-format.md line 457), so a reload keeps the flask and loses the palette. Only water, oil, acid and blood are collectible (`Flask.collectibleLiquids`, `Sources/SimulationCore/Session/Flask.swift`), so the 8-material palette cap is unreachable, and `MaterialDiscovery` (GamePresentation) only filters the brush picker, not the palette.

## Scope
Make every collected cell have exactly one owner and one persistence rule, according to the answer below:
- Option 1: the flask is the only liquid inventory. Remove `materialPalette`, `paletteCount`, `paletteMaterials`, `paintFromPalette`, `addToPalette` and the palette in `CarriedRunState`; `CaveRun` gains one call that places a chosen flask material at a cell in reach and spends one flask cell (the call the paint input goals use). No save change. PLAN.md lines 891-894 are rewritten.
- Option 2: keep both stocks, with an explicit transfer action; the palette is added to the save (`SaveCodec.rulesVersion` bump, `persistence-core` area), and a collect never fills both.

Either way: the collectible set stays water, oil, acid, blood (lava, steam, slime and magic liquid stay uncollectible, written in `docs/interfaces/cave-world-and-cave-run.md`), and the discovery gate is documented as presentation-only. Out of scope: paint input, HUD, shop offers, the 148-command drop.

## Acceptance
- A test shows collect, pour, collect again cannot raise any inventory count above the cells actually taken from the world.
- The inventory left after save and load equals the inventory before it, with a round-trip test (and, for option 2, a `rulesVersion` bump plus a load test of an older save).
- `grep -rn "paintFromPalette\|materialPalette" Sources AppleHost` matches the chosen design only (option 1: no hits outside migration-free docs).
- `docs/interfaces/cave-world-and-cave-run.md` and `docs/interfaces/save-format.md` describe the one rule.

## Blocked
Which liquid inventory model does the run use? Today one collected cell counts in both the flask and the material palette (PLAN.md lines 891-894, merged 0.273.0 `character-paint-inventory`). A pour returns only the flask's copy, so collect, pour, collect again adds a palette cell each round, and a save keeps the flask and drops the palette.
1. The flask is the only liquid inventory: the palette is removed and paint spends flask cells. Recommended: no save change, and the flask fills of Todo `sanctuary-shop-mix` cover refills (`sanctuary-palette-refills` is then dropped). This removes the palette merged in 0.273.0.
2. Flask and palette stay as two stocks: a collect fills the flask only, an explicit transfer moves cells into the palette, and the palette is saved (`SaveCodec.rulesVersion` bump).
3. Something else.
