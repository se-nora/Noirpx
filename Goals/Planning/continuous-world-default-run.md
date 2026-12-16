---
id: continuous-world-default-run
title: Make the continuous world the default New Run
status: planning
priority: 24
complexity: 8
runner: claude
track: noita
depends: [streamed-run-gold, streamed-run-flask, streamed-band-progression, streamed-sanctuary-shop, streamed-sanctuary-perks, streamed-save-wand-state]
blocked-by: []
areas: [app-host, sim-rules, persistence-core, ui]
---

## Why
world-continuous-descent asked for one world per run. New Run still starts Cave Run, which swaps worlds between levels.

## Scope
Owner decision needed first: once the streamed run matches Cave Run, should New Run start the continuous world, or should both modes stay? Then make that change to the menu, saves and documents.

## Acceptance
- The owner's answer is recorded, and New Run on macOS and iOS does what it says.
- Saves, menu and documents describe the same modes.
