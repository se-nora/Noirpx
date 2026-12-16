---
id: streamed-sanctuary-perks
title: Perk choice inside the in-world sanctuaries
status: planning
priority: 22
complexity: 7
runner: claude
track: noita
depends: [world-continuous-descent, sanctuary-perk-choice]
blocked-by: []
areas: [sim-rules, persistence-core, hud]
---

## Why
A streamed run has no perks, so depth does not change the character the way it does in Noita.

## Scope
The sanctuary perk choice (from sanctuary-perk-choice) in the streamed sanctuary rooms, kept for the rest of the run and saved. To design: when the choice is offered and how it interacts with the first-visit heal.

## Acceptance
- A test takes one perk per sanctuary in a streamed run and finds it active after leaving and after save and load.
- A sanctuary already used offers no second choice.
