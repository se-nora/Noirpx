---
id: entity-entry-splash
title: Creatures and rigid bodies splash too
status: planning
priority: 45
track: noita
depends: [player-body-splash]
blocked-by: []
areas: [sim-rules, entities]
runner: claude
---

## Why

PLAN.md pillar 1 (living material world): once the player throws water on entry, a creature or a rock dropping into
the same pool without a splash reads as wrong.

## Scope

- Reuse the throw primitive and speed threshold from `player-body-splash` for creatures and rigid bodies entering
  liquid or landing hard on sand.
- Optional: a small wake while swimming or levitating through liquid.
- Non-goals: buoyancy (`rigid-body-buoyancy`), splash sound.

## Acceptance

- A creature and a rigid body dropped into a pool each throw cells above the surface; slow entry throws nothing.
- Matter is conserved, and many bodies entering in one tick stay within the throw limits.
