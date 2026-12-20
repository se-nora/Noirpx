---
id: player-healing-sources
title: An in-run heal source beyond sanctuary and the max-health perk
status: planning
priority: 62
complexity: 4
track: noita
depends: []
blocked-by: []
areas: [sim-rules]
runner: claude
---

## Why

Parent health-damage-system post-M4 item "player-healing": today HP only returns
at the sanctuary or via the maxHealth perk, so a hurt run has no in-run recovery,
which Noita-like play relies on (healing liquid, regeneration). Refinement picks
the one heal source to build first (healing material or flask, regeneration
perk, or heal pickup) and states the choice and why in the refined goal.

## Scope

- One heal source, healing in thousandths capped at `effectiveMaxHealth`, never
  reviving a dead player.
- Out of scope: other heal sources, UI numbers, a player ResistanceProfile.

## Acceptance

- Tests: the heal raises health, caps at effectiveMaxHealth, does nothing after
  death, and works with blood money's reduced maximum.
- Deterministic replay and save/restore mid-heal are identical.
- Showcase scenario of the heal, MP4 path in QA evidence.
