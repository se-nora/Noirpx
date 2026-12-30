---
id: streamed-sanctuary-crafting
title: Craft spells in a Streamed Run sanctuary
status: todo
priority: 26
complexity: 3
epic: spells-and-wands
depends: [streamed-run-seed-and-modifiers]
blocked-by: []
areas: [app-host, simulation-worker, game-presentation, docs-interfaces]
runner: claude
refinement-costs: 5.85
refinement-costs-architect: 2.52
refinement-costs-manager: 3.33
---

## Why

In a Cave Run the player crafts spells in a sanctuary. In a Streamed Run,
crafting needs the `craftAnywhere` perk, which is never offered and only comes
from a launch option. A normal Streamed Run therefore has no crafting at all,
although its world already has sanctuary rooms.

## Scope

Already working in a Streamed Run once the gate allows it (the `craftAnywhere`
path): the `C` key, the crafting panel, material picking, delivery into the
wand, closing the grid when crafting stops being allowed, and saving the wand.
Only the gate is missing:

- `CraftingGating.isAllowed` takes a required `inStreamedSanctuary` argument (no
  default). Allowed means the run is playing and is in a Cave Run sanctuary, in
  a streamed sanctuary, or holds `craftAnywhere`.
- The app (`GameModel.isCraftingAllowed`) passes the published
  `inStreamedSanctuary`. The worker (`SimulationWorker.deliverCraft`) decides
  from the live run (`StreamedRun.sanctuaryIndex` and its outcome). Today the
  worker's streamed branch assumes a playing run, so with `craftAnywhere` it
  delivers to a dead one; that stops too.
- A `noSanctuary` run gets no sanctuary crafting, checked by app and worker
  alike; `craftAnywhere` still works there.
- Do not publish a Cave Run sanctuary state for a streamed room and leave
  `isAllowedInSanctuary` alone: both would also switch wand editing, the boss
  bar and music.
- A sanctuary panel hides while the crafting grid is open, in both run kinds
  (the Cave Run panel already does). Write that rule into
  `docs/interfaces/hud.md`. If the streamed shop panel
  (`streamed-shop-panel`) exists at delivery, make it follow the rule and test
  it.
- Presence means the same as for the "Sanctuary" readout and the heal: the body
  centre anywhere inside the room, undercroft included.
- `editing-session` may move these names into its `EditingSession` module;
  search again before editing.

Showing it: no showcase scenario. Streamed scenarios accept only movement
inputs and `CaptureComparison` draws them with crafting disallowed, so a
scenario would have to bypass the gate under test. Instead:

- A headless route `scripts/headless-states/streamed-sanctuary-crafting.script`
  (start from `streamed-sanctuary.script`; pick a recipe and seed whose
  ingredients can be chosen at the room), listed in `docs/game-states.md`.
- A `UICatalog` entry with the crafting grid open in a streamed sanctuary.

Non-goals: new recipes, ingredient costs, wand editing, the shop, perks, an
iOS crafting button (`touch-remaining-actions`), pausing while the grid is open,
creature damage inside the room, changing Cave Run crafting.

## Acceptance

- [ ] Without `craftAnywhere`, a host test stands in a streamed sanctuary, opens
      the grid, crafts a recipe, finds the spell in the published wand and casts
      it.
- [ ] Outside a sanctuary the app refuses and the ingredients stay in the grid;
      a `.tryCraft` command sent straight to the worker is refused too.
- [ ] Leaving the room with the grid open closes it.
- [ ] The worker refuses a craft for a dead streamed run, with `craftAnywhere`
      too.
- [ ] Inside the room the published `sanctuaryState` stays `.notInSanctuary` and
      wand editing is refused.
- [ ] A `noSanctuary` run refuses crafting in its rooms.
- [ ] A crafted spell survives save, quit and continue of the streamed run.
- [ ] Cave Run crafting delivery tests pass unchanged, `CraftingGating` tests
      change only for the new argument, and sandbox playback still cannot craft.
- [ ] The headless route passes, and its captures show the open grid and the
      crafted spell in the wand. The catalog shows the grid in a streamed
      sanctuary. The Result says why there is no showcase scenario.
- [ ] The new rule is in `docs/interfaces/spells-crafting.md` (mode table and
      Crafting Gating), `README.md` and `PLAN.md`.

## Result

Written at delivery.
