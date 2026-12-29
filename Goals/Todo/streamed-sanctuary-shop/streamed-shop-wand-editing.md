---
id: streamed-shop-wand-editing
title: Edit the wand at the streamed shop counter
status: todo
priority: 23
complexity: 5
runner: claude
track: noita
depends: [streamed-shop-panel]
blocked-by: []
areas: [sim-rules, app-host, simulation-worker, hud]
group: streamed-sanctuary-shop
---

## Why
PLAN.md pillar 2 (spellcraft). Cave Run's sanctuary lets the player rearrange the
wand after shopping; in a streamed run a bought spell stays where it lands.

## Scope
- Open the existing wand edit panel from the streamed shop panel. The worker
  already handles the edit commands; the host gate (`AppleHost/GameModel.swift`)
  keeps them shut outside a Cave Run sanctuary.
- The world is live, unlike Cave Run's sanctuary, so an edit must not undo what
  happens during it: committing must not write back stale cooldowns, discarding
  must not restore an older wand, purchases are refused while editing, and
  leaving the zone or the run ending closes the edit.
- Non-goals: editing outside the counter zone, assembling wands from parts, new
  edit features, Cave Run behaviour.

## Acceptance
- A test swaps two wand slots at the counter; the order survives save and load.
- Editing outside the zone is refused; leaving the zone closes the edit.
- A test casts during an edit and then commits, and another discards: neither
  restores mana, cooldown or slots from before the cast.
- A headless screenshot and a `UICatalog` picture show the edit panel in a
  streamed run.
- Cave Run wand editing tests pass unchanged.

## Result

Written at delivery.
