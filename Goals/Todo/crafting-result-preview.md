---
id: crafting-result-preview
title: The crafting panel shows which spell the grid will make
status: todo
priority: 22
complexity: 3
epic: spells-and-wands
depends: []
blocked-by: []
areas: [game-presentation, hud, app-host, docs-interfaces]
runner: claude
refinement-costs: 3.80
refinement-costs-architect: 1.40
refinement-costs-manager: 2.13
refinement-costs-po: 0.27
---

## Why

Crafting needs an exact shape in the 3x3 grid, and the panel never says whether
the shape is right. `CraftingLayout.craftingPanel` draws the result slot empty
at all times, although the slot is itself the Craft button, so the player presses
it and either a spell appears in the wand or nothing happens. With 22 recipes in
`RecipeRegistry`, that is guesswork. A full wand makes it worse: Craft replaces
the selected spell without saying so.

## Scope

Names are from 2026-12-30; search again before editing.

### 1. What the panel says

The result slot stays the Craft button. It moves to the left of the panel and the
text goes beside it, so the panel gets no taller (it already fills a 480x270
canvas).

- **Match:** the spell's name (`Recipe.output.name`). A footprint spell also shows
  mana and cooldown in the wand strip's notation (`8mp`, `cd30`); the mana is the
  perk-adjusted figure the strip shows. A modifier shows its name and
  "Modifier". A modifier is told by `flags.contains(.isModifier)`, never by an
  empty footprint: Bomb, Gunpowder Blast and Digging Bolt have no footprint
  material and still cost mana.
- **Full wand:** when `Wand.slotIndexForNewSpell` is occupied, the panel also
  says "Replaces <spell>" with the spell in that slot.
- **Empty grid** and **no match** show different text.
- **Wand edit open** (`C` opens crafting over it): the panel says that nothing
  can be crafted during a wand edit. If `editing-session` has already landed,
  this state cannot occur; leave it and its tests out.

The match comes from `RecipeRegistry`, the same matching Craft uses, not a copy
of it. `DisplayListState` already carries the grid, the wand, the wand edit flag
and the perks, so no new host state is expected.

### 2. Clicks inside the panel

The panel background is itself the close button today, so a click that misses a
slot closes the panel, while the hint says "tap outside to close" and a click
outside does not close it.

- The background swallows the click (`.hudPanel`, as other panels do).
- A Close control in the title row closes the panel.
- The hint reads "Press C to close".
- Clicks outside the panel behave as today, so the material picker stays usable
  while crafting. Do not add a full-canvas close region.

### 3. Docs

The crafting panel entries in `docs/interfaces/hud.md` and
`docs/interfaces/spells-crafting.md`.

### Out of scope

New recipes, matching rules, costs, what Craft does (a full wand still loses the
selected spell), showing the short wait for the worker's answer, where crafting
is allowed (`streamed-sanctuary-crafting`), the editing module
(`editing-session`), wand assembly (`wand-component-assembly`), a list of
recipes (`crafting-recipe-reference`), a touch button that opens crafting
(`touch-remaining-actions`).

## Acceptance

- [ ] For every recipe in the registry, its pattern in the grid shows that
      recipe's name. The test loops over the registry.
- [ ] A smaller shape shifted within the 3x3 shows the same name; one extra
      filled cell shows the no-match text, which differs from the empty-grid
      text.
- [ ] Every recipe has a non-empty, unique name (test).
- [ ] The mana shown equals the wand strip's figure for the same spell, with and
      without the `spellEfficiency` perk. Every modifier recipe shows "Modifier";
      Bomb, Gunpowder Blast and Digging Bolt show their mana and cooldown.
- [ ] Through the real app path (`AppleHostTests/CraftingDeliveryTests`), with a
      free wand slot and with a full wand: Craft delivers the spell the panel
      named, and with a full wand it overwrites the spell that "Replaces" named.
      Selecting another slot changes the named spell.
- [ ] While a wand edit is open and the grid matches, the panel shows the refusal,
      and pressing Craft leaves the grid and the wand unchanged (dropped if
      `editing-session` landed first).
- [ ] A click on the panel background or between slots leaves the panel open, the
      Close control closes it, and a material can still be picked while it is
      open (hit-region and host tests).
- [ ] Every recipe's name, figures and the longest "Replaces" line lie inside the
      panel on 480x270, 667x375, 375x667 and 852x393, and the panel is no taller
      than before (layout test over the registry).
- [ ] `testCraftingPanelClearsTheWandSlotStrip` and `MaterialSwatchColorTests`
      pass unchanged.
- [ ] `UICatalog` has entries for the empty, unmatched, matched, modifier and
      replaces states, and one phone portrait entry; each picture was opened and
      reads correctly.
- [ ] Simulation digests and `Tests/ScenarioFingerprints/` are unchanged.
- [ ] No showcase scenario: scenarios render with crafting closed
      (`CaptureComparison`). The Result says so and names the catalog pictures.

## Result

Written at delivery.
