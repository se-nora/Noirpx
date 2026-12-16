---
id: streamed-sanctuary-shop
title: Shop inside the in-world sanctuaries
status: planning
priority: 21
complexity: 7
runner: claude
track: noita
depends: [streamed-run-gold]
blocked-by: []
areas: [sim-rules, hud, app-host, persistence-core]
---

## Why
Cave Run's sanctuary sells offers between levels; the in-world sanctuaries of the streamed world only heal.

## Scope
The existing offers and shop panel in the streamed sanctuary room; stock survives leaving and save/load. To design: how the panel opens and whether the world pauses while it is open.

## Acceptance
- A test buys an offer with gold in a streamed sanctuary under Cave Run prices.
- Stock is the same after leaving and after save and load.
