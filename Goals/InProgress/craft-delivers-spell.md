---
id: craft-delivers-spell
title: A successful craft puts the spell in a wand the player can use
status: inprogress
priority: 4
complexity: 6
track: noita
depends: [wand-slot-strip-in-app]
blocked-by: []
areas: [app-host, ui, sim-rules, sim-engine]
runner: claude
---

## Why

Crafting consumes the grid ingredients and delivers nothing. Confirmed by
tracing the only craft path, not reproduced at runtime:

- The result slot's `.craft` hit region (`CraftingLayout`) reaches
  `GameModel.handleActionTag`, then `GameModel.tryCraft()`, the only caller.
- `tryCraft()` consumes through `CraftingGrid.tryCraft`, builds a `Spell` and
  drops it, then enqueues `.tryCraft`, which carries no payload.
- `SimulationWorker.applyCommand` ignores `.tryCraft`; `applyStreamedCommand`
  drops it in `default`.
- A failed match already consumes nothing.

Delivery alone does not make the spell usable. `CraftingGating.isAllowed`
opens crafting only when the outcome is not `.playing`, which means after
death, and the next run builds a new `WandController`. The sanctuary keeps
the outcome `.playing`, and nothing in the app reaches it yet
(`level-complete-transition-wiring`). The owner's decision: "it should work
in the sanctuary or with a \"craft anywhere\" perk, and the perk should be a
launch option".

Matching is also too loose. A `nil` cell in `Recipe.pattern` is a wildcard,
so extra material still yields a spell, and `damage_plus` shadows
`divide_by` (found by reading code, not run). The owner's rule: "crafting
should not yield results just because the thing is filled, it should only
yield result for an exct match". And: "if a pattern is smaller it should be
able to be shifted around in the crafting area, but all other things should
then be empty".

## Scope

- A recipe matches only its exact shape, translated (not rotated or mirrored)
  to any offset where it fits the 3x3, with every other cell empty.
  Consumption follows the matched offset (`CraftingGrid.consumeInputs` indexes
  the unshifted pattern today). Update the comments,
  `docs/interfaces/spells-crafting.md` and tests that rely on wildcards or
  priority order, and the stale "15 recipes" comment (there are 18).
- Crafting is allowed in the sanctuary, or during play with a new
  `craftAnywhere` perk. This replaces the death-screen rule in
  `CraftingGating`.
- The app launch argument `--craft-anywhere` grants the perk to every run of
  that launch (assumed meaning of "launch option"). Sanctuary perk offers do
  not include it, and offers for a given seed stay unchanged.
- The crafted `Spell` travels with the worker command and goes into the first
  empty wand slot, else replaces the active slot, for Cave Run and streamed
  runs. The worker's wand is authoritative.
- Ingredients are consumed only when the spell is delivered.

## Acceptance

- Tests: a successful craft shows the spell in the published wand; a failed
  craft leaves the grid and the wand unchanged; full wand replaces the active
  slot.
- Tests: every valid offset of every recipe (43 across the 18) yields that
  recipe and consumes the cells at that offset; an extra filled cell yields
  nothing and consumes nothing.
- Tests: allowed in the sanctuary and with the perk, refused otherwise,
  death screen included.
- The macOS app, launched with `--craft-anywhere`, shows the crafted spell in a wand.
- A showcase scenario, or the reason none fits in `## Result`.

## Result

A craft now puts the spell in the wand: the first empty slot, else the selected
one, in Cave Run and streamed runs. The worker applies the gating rule itself
and answers each craft; ingredients leave the grid only on a delivery, and the
grid takes no input while a craft is unanswered. Recipes match their exact shape
at any offset (18 recipes, 43 placements). Crafting is allowed in a sanctuary or
with the `craftAnywhere` perk (`--craft-anywhere`), which is never offered and
leaves offers for a seed unchanged. Leaving the allowed state closes the panel.

No showcase scenario: a sandbox script has only move, jump, levitate, cast and
paint inputs and runs without a crafting grid or the app host, so it cannot show
a craft. Scenario fingerprints are unchanged.

Left open: iOS has no control that opens crafting; no sanctuary is reachable in
the app yet; a save made with the flag keeps the perk.
In one frame after a delivery the published wand can still lack the spell, so a
wand edit opened then would drop it on commit (needs a sanctuary). A committed
slot reorder reaches `wands[0]` only when a craft follows, so a level change or
sanctuary purchase can still lose it, as before this goal.
