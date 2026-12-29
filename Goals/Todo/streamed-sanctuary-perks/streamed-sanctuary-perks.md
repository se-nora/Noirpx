---
id: streamed-sanctuary-perks
title: Perk choice inside the in-world sanctuaries
status: todo
priority: 22
complexity: 2
runner: claude
track: noita
depends: [streamed-perks-core, streamed-perks-panel]
blocked-by: []
areas: [sim-rules, persistence-core, app-host, hud]
group: streamed-sanctuary-perks
refinement-costs: 6.90
refinement-costs-architect: 2.48
refinement-costs-manager: 3.73
refinement-costs-po: 0.69
---

## Why
PLAN.md pillar 4 (descent and run structure). Cave Run's sanctuary gives one
free perk out of three between levels, as Noita's Holy Mountain does; a streamed
run has no perks, so depth does not change the character. This parent closes
when a player can take a perk in every in-world sanctuary.

## Scope
No code. The pass checks that the merged sub-goals together meet the acceptance
below and records it in `## Result`.

- `streamed-perks-core`: the choice, every offerable perk's effect in a streamed
  run, the save format.
- `streamed-perks-panel`: the altar and the perk panel in the app. This is the
  first version a player can use.

Settled for all sub-goals: one free perk out of three per sanctuary, taken at a
perk altar zone on the hall floor that is separate from the shop counter; the
panel opens by standing there (no new input) and the world keeps running; offers
are drawn on the first visit and an untaken choice waits for a later one; taking
a perk is independent of the one-time heal; the offer pool is Cave Run's.

Non-goals: perks for gold (`streamed-shop-perk-offers`), new perks, a HUD list
of held perks, player statuses (`streamed-run-player-statuses`).

## Acceptance
- Every sub-goal in `depends` is merged.
- Merged tests show a perk taken in a streamed sanctuary active after leaving
  and after save and load, and no second choice in a sanctuary where one was
  taken; `## Result` names them.

## Result

Written at delivery.
