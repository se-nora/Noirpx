---
id: streamed-sanctuary-crafting
title: Craft spells in a Streamed Run sanctuary
status: planning
priority: 26
complexity: 4
track: noita
depends: []
blocked-by: []
areas: [app-host, game-presentation, sandbox-scenarios]
runner: claude
---

## Why

In a Cave Run the player crafts spells in a sanctuary. In a Streamed Run,
crafting needs the `craftAnywhere` perk, which is never offered and only comes
from a launch option. A normal Streamed Run therefore has no crafting at all,
although its world already has sanctuary rooms.

## Scope

- Inside a Streamed Run sanctuary room (`StreamedRun.sanctuaryIndex` is not nil)
  the player can open the crafting grid and craft, on the same terms as in a
  Cave Run. Outside, it is refused and an open grid closes.
- The worker's delivery check and the app's `isCraftingAllowed` agree.
- Do not publish a Cave Run sanctuary state to get this: that would also switch
  wand editing, the boss bar and music (see `streamed-shop-panel`).
- For refinement to check: that the streamed HUD offers a way to pick the
  ingredient material, how the grid and the planned shop panel share the screen,
  and the order with `editing-session`, which rebuilds the crafting editor.
- If streamed run modifiers have landed (`streamed-run-seed-and-modifiers`), a
  `noSanctuary` run gets no sanctuary crafting.
- Non-goals: new recipes, ingredient costs, wand editing, the shop, perks,
  changing Cave Run crafting.

## Acceptance

- [ ] Without any launch option, a host test stands in a streamed sanctuary,
      crafts a recipe, finds the spell in the wand and casts it.
- [ ] The same attempt outside a sanctuary is refused, and ingredients stay in
      the grid.
- [ ] Leaving the room with the grid open closes it.
- [ ] Wand edit availability, the boss bar and music are unchanged by entering
      the room.
- [ ] A crafted spell survives save and resume of the streamed run.
- [ ] Cave Run crafting tests pass unchanged, and sandbox playback still cannot
      craft.
- [ ] The `streamed-sanctuary-crafting` showcase crafts and casts a spell inside
      its time box, a test asserts it, and the MP4 path is in the QA evidence. If
      a scenario still cannot drive a craft (it runs without a crafting grid or
      the app host), the Result says so and headless captures replace it.
- [ ] The mode table in `docs/interfaces/spells-crafting.md` is updated.

## Result

Written at delivery.
