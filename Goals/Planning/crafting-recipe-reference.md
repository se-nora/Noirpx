---
id: crafting-recipe-reference
title: Look up the shapes for spells whose materials you have found
status: planning
priority: 29
track: noita
depends: []
blocked-by: []
areas: [game-presentation, hud]
runner: claude
---

## Why

The game has 22 crafting recipes with exact 3x3 shapes, and nothing in the app
lists them. A player who has not read the source can only find a spell by
trying materials in nine cells. Crafting is a main way to build a wand, so most
of its content stays unseen.

## Scope

- A recipe view opened from the crafting panel. Each entry shows the spell's
  name (`Recipe.output.name`) and its shape with the materials.
- Assumed reveal rule: a recipe appears once every material in its shape has
  been discovered (`MaterialDiscovery`), so finding materials teaches spells.
  Keep the rule in one place, so showing all recipes from the start is a
  one-line change. The view says how many recipes are still hidden.
- Refinement checks that every ingredient can be discovered in normal play; a
  recipe that could never appear is a finding to report.
- Paging or scrolling so that all recipes are reachable on phone portrait.
- Refinement decides whether opening the view needs host wiring or a key, and
  adds `app-host` and `input-adapters` to the areas if so.

Discovery lasts for one app session today. Keeping it across launches is not
part of this goal.

Out of scope: filling the grid from the list, new recipes, a preview of the
current grid (`crafting-result-preview`), a creature or spell compendium,
material mixing in the world (`material-alchemy-shift`).

## Acceptance

- [ ] With a given set of discovered materials, exactly the recipes made only of
      those materials are listed. Discovering the last missing one adds its
      recipe.
- [ ] Every listed shape, entered in the grid, matches the recipe it is listed
      for. The test loops over the registry.
- [ ] Opening, paging and closing the view leave the crafting grid and the world
      unchanged.
- [ ] With everything discovered, all recipes are reachable by click on Mac and
      by tap on phone portrait.
- [ ] UI catalog entries show the view with no, some and all recipes revealed.
- [ ] Simulation digests and scenario fingerprints are unchanged.
- [ ] A showcase scenario shows it, or the Result says why none fits.
