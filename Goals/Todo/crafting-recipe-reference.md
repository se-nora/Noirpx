---
id: crafting-recipe-reference
title: Look up the shapes for spells whose materials you have found
status: todo
priority: 29
complexity: 4
epic: spells-and-wands
depends: [crafting-result-preview, editing-session]
blocked-by: []
areas: [game-presentation, hud, app-host, docs-interfaces]
runner: claude
refinement-costs: 3.80
refinement-costs-architect: 1.40
refinement-costs-manager: 2.13
refinement-costs-po: 0.27
---

## Why

The game has 22 crafting recipes with exact 3x3 shapes, and nothing in the app
lists them. A player who has not read the source can only find a spell by trying
materials in nine cells. Crafting is a main way to build a wand, so most of its
content stays unseen.

## Scope

Names are from 2026-12-30; search again before editing. `editing-session` lands
first and holds the crafting state, so the list's page state goes where that
module puts it.

### 1. The list

- A "Recipes" button in the crafting panel. The list is drawn in place of the
  grid, inside the same panel, with Prev, Next and Back controls. No new key, so
  no input adapter changes.
- Each entry shows the spell's name (`Recipe.output.name`) and its 3x3 shape,
  with the materials as swatches and by name.
- Paging so that every revealed recipe is reachable on the smallest canvases.
  `SandboxScreens.swift` has a paging pattern to follow.
- Closing crafting closes the list; opening crafting again shows the grid.

### 2. What is revealed

A recipe appears once every material in its shape has been discovered
(`MaterialDiscovery`). The brush offers every material and does not follow this set
(`brush-offers-every-material`). The rule sits in one place, so showing all recipes is a one-line change. The view says how many
recipes are still hidden.

Two facts the Result records, without changing them here:

- Discovery lasts for one app session; it is not reset per run or kept across
  launches.
- In a Cave Run the discovery scan reads every chunk of the level, not only the
  visible ones (`GameModel.scanAndDiscover`), so most recipes may be revealed at
  once. A streamed run scans around the camera. Changing the scan is a separate goal.

All 14 ingredient materials are drawable. World generation places twelve; fire
and steam come from reactions.

### 3. Docs

`docs/interfaces/hud.md` and `docs/interfaces/spells-crafting.md`.

### Out of scope

Filling the grid from the list, new recipes, a preview of the current grid
(`crafting-result-preview`), keeping discovery across launches, the discovery
scan, a creature or spell compendium, material mixing in the world
(`material-alchemy-shift`), a touch button that opens crafting
(`touch-remaining-actions`).

## Acceptance

- [ ] With a given set of discovered materials, exactly the recipes made only of
      those materials are listed. Discovering the last missing one adds its
      recipe.
- [ ] The hidden count equals the registry's recipe count minus the revealed
      recipes.
- [ ] Every listed shape, entered in the grid, matches the recipe it is listed
      for. The test loops over the registry.
- [ ] With everything discovered, following Next from the first page lists each
      recipe exactly once, and every control's hit region lies inside the panel,
      on 480x270, 667x375, 375x667 and 852x393 (layout test).
- [ ] Opening, paging, Back and closing leave the crafting grid unchanged and send
      no command to the simulation (host test).
- [ ] Closing crafting from the list and opening it again shows the grid.
- [ ] `UICatalog` has entries for the list with none, some and all recipes
      revealed, and one phone portrait entry; each picture was opened and reads
      correctly.
- [ ] Simulation digests and `Tests/ScenarioFingerprints/` are unchanged.
- [ ] The Result says how each of the 14 ingredients can be found in normal play,
      or names the recipes that cannot be revealed, and records the Cave Run scan.
- [ ] No showcase scenario: scenarios render with crafting closed
      (`CaptureComparison`). The Result says so and names the catalog pictures.

## Result

Written at delivery.
