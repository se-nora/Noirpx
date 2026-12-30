---
id: found-wand-in-vault
title: A sealed vault can hold a wand that the player swaps for their own
status: todo
priority: 43
epic: spells-and-wands
depends: [found-wand-swap, found-wand-panel, found-wand-controller-button]
blocked-by: []
areas: [sim-rules, hud, app-host, input-adapters, persistence-core]
runner: claude
complexity: 2
group: found-wand-in-vault
refinement-costs: 3.74
refinement-costs-architect: 1.34
refinement-costs-manager: 2.14
refinement-costs-po: 0.26
---

## Why
PLAN.md pillar 2 (wands have stats and slot order) and pillar 4. Exploring never
finds a whole wand: a different wand comes only from the sanctuary shop or from
parts. This parent closes when a player can find a wand in a level, compare it
with their own and swap to it on every input they play with.
`creature-carried-wand-drop` covers wands from kills and waits on the owner.

## Scope
No code. The pass checks that the merged sub-goals together meet the acceptance
below and records it in `## Result`.

- `found-wand-swap`: the wand in its vault, the take action on keyboard and
  touch, the swap, save support. This is the first version a player can use.
- `found-wand-panel`: both wands' spells and stats shown in reach.
- `found-wand-controller-button`: taking with a game controller, once the game
  has one.

Assumptions, for the owner to overrule:
- Taking swaps with the active wand, as a shop purchase does
  (`CaveRun.purchaseSanctuaryOffer`). No code switches to a second wand, so an
  added wand could not be cast.
- A level holds at most one found wand, and it is lost when the level is left.

Non-goals: wand drops from creatures and what happens at 8 wands
(`creature-carried-wand-drop`), switching to a second wand
(`sanctuary-purchase-target-wand`), wands in the Streamed Run or in structure
rooms, scaling strength by level, shuffled wands.

## Acceptance
- [ ] Every sub-goal in `depends` is merged.
- [ ] Merged tests show a found wand taken and taken back with every field equal,
  and kept across save and load; `## Result` names them.

## Result
Not started.
