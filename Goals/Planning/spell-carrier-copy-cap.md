---
id: spell-carrier-copy-cap
title: Bound the projectiles one cast can fire with stacked copy modifiers
status: planning
priority: 35
depends: []
blocked-by: []
areas: [spell-system]
track: noita
runner: claude
---

## Why

Copy modifiers ahead of a carrier multiply without a limit, and `multicast`,
`double_cast` and `divide_by` cost 0 mana and have no cooldown. Five `multicast`
and one spell in a 6-slot wand would fire 243 projectiles from one cast, 8 slots
2187, and `Simulation` has no projectile limit. Found by reading
`WandController.fireSlot` and `applyModifier`; not reproduced in a run, and how
easily a player collects that many modifiers is unchecked.

## Scope

Confirm the count with a test, measure what such a cast costs a tick, and decide
whether to cap copies per cast and at what number.

## Acceptance

- [ ] A test fixes the largest number of projectiles one cast can fire.
- [ ] A wand stacked past that number fires no more than it.
