---
id: crafting-result-preview
title: The crafting panel shows which spell the grid will make
status: planning
priority: 22
track: noita
depends: []
blocked-by: []
areas: [game-presentation, hud]
runner: claude
---

## Why

Crafting needs an exact shape in the 3x3 grid, and the panel never says whether
the shape is right. `CraftingLayout.craftingPanel` draws the result slot empty
at all times (its own comment calls that slice 1), so the player presses Craft
and either a spell appears in the wand or nothing happens. With 22 recipes in
`RecipeRegistry`, that is guesswork.

## Scope

- The result slot shows the spell the current grid makes: its name
  (`Recipe.output.name`) and a few key figures. Refinement picks them; mana and
  cooldown are the first candidates. Displayed costs follow the perk rule in
  `docs/interfaces/spells-crafting.md`.
- A grid that matches no recipe shows a clear "no spell" state. An empty grid
  looks different from a wrong one.
- When Craft would be refused although the shape matches, the panel says so.
  Refinement lists the cases; `GameModel.tryCraft` already refuses during a wand
  edit and while an earlier craft is unanswered, and the worker can refuse too.
- The preview uses the same matching as Craft (`RecipeRegistry`), not a copy.
- `DisplayListState` already carries `craftingGrid`; refinement checks whether
  the refusal cases need more published state, and adds the `app-host` area if
  they do.

Out of scope: new recipes, matching rules, ingredient costs, where crafting is
allowed (`streamed-sanctuary-crafting`), the editing module (`editing-session`),
wand assembly (`wand-component-assembly`), a list of recipes
(`crafting-recipe-reference`).

## Acceptance

- [ ] For every recipe in the registry, its pattern in the grid shows that
      recipe's name. The test loops over the registry.
- [ ] A smaller shape shifted within the 3x3 shows the same name; one extra
      filled cell shows "no spell".
- [ ] Every recipe has a non-empty, unique name (test).
- [ ] The preview never disagrees with what Craft then does, refusals included.
- [ ] UI catalog entries show the empty, matched, unmatched and refused states,
      readable on Mac and phone portrait.
- [ ] Simulation digests and scenario fingerprints are unchanged.
- [ ] A showcase scenario shows it, or the Result says why none fits.
