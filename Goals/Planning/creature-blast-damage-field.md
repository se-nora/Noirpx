---
id: creature-blast-damage-field
title: Creature suicide blasts ignore the species damage value
status: planning
priority: 40
complexity: 3
track: noita
depends: []
blocked-by: []
areas: [entities]
runner: claude
---

## Why

Each species declares `explosionDamage` and `Creature.ExplosionSpawn` carries
`damage` (twice that value), but `CaveRun` builds the `ExplosionInput` from
centre, radius and power only. Tuning the value changes nothing.

## Scope

Decide between applying the species damage to what a suicide blast hits and
removing the field, then do that. Blast reach and painted blasts are out of
scope.

## Acceptance

- No species value or spawn field is left that has no effect.
- A unit test pins the damage a suicide blast deals to the player and to a
  creature.

## Result
