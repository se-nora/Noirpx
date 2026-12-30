---
id: streamed-shop-wand-editing
title: Edit the wand at the streamed shop counter
status: todo
priority: 23
complexity: 5
runner: claude
track: noita
depends: [streamed-shop-panel, wand-edit-sends-rearrangement, editing-session]
blocked-by: []
areas: [sim-rules, app-host, simulation-worker, hud]
group: streamed-sanctuary-shop
---

## Why
PLAN.md pillar 2 (spellcraft). Cave Run's sanctuary lets the player rearrange the
wand after shopping; in a streamed run a bought spell stays where it lands.

## Scope
- Open the existing wand edit panel from the streamed shop panel. Two places
  refuse it in a streamed run today: the fact that wand editing is allowed, which
  `GameModel` gives to `EditingSession`, and the run, which refuses every
  rearrangement. Both allow it while the player is in the counter zone and alive,
  from one shared rule.
- The world is live, unlike Cave Run's sanctuary. The earlier goals cover most of
  that: a commit sends only the new order, so it cannot write back old cooldowns;
  a discard sends nothing; and the session closes the edit once it is no longer
  allowed. Write no second copy of these rules here.
- Purchases are refused while the edit is open.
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
