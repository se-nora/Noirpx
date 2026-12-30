---
id: creature-blast-damage-field
title: Remove the unused creature explosion damage field
status: todo
priority: 40
complexity: 3
epic: creatures
depends: []
blocked-by: []
areas: [entities, sim-rules]
runner: claude
refinement-costs: 0.39
refinement-costs-general-purpose: 0.36
refinement-costs-manager: 0.03
---

## Why
`CreatureSpecies.explosionDamage` (CreatureSpecies.swift:110, values 0 to 3), the
`Creature.explosionDamage` accessor (Creature.swift:196) and `Creature.ExplosionSpawn.damage`
(Creature.swift:305-316, set to twice the species value at :615-618) have no effect: `CaveRun`
builds `ExplosionInput(center:radius:power:)` at CaveRun.swift:764-767 and never reads `damage`.
Blast damage is already one rule: creatures take `power` inside `explosionDamageReach(radius:)`
and the player takes `min(maxExplosionHitPoints, explosionHitPointsPerRadiusCell * radius)` per
event. A per-species damage would contradict that rule, so the field goes.

## Scope
- Delete the species field and its catalog values, the `Creature` accessor and
  `ExplosionSpawn.damage`; update the three test sites that read them
  (CreatureSpeciesTests.swift:27, :97, :151; LootTableTests.swift:131; MovementStepperTests.swift:511).
- Species tuning of suicide blasts goes through `explosionRadius` and power, which already exist.
- Out of scope: blast reach, painted blasts, the unified damage rule itself.

## Acceptance
- `grep -rn explosionDamage Sources Tests docs` finds nothing outside the unified damage rule
  names (`explosionDamageReach`, `explosion-damage-*` docs).
- A unit test pins the damage a crawler suicide blast deals to the player (radius rule) and to a
  neighbouring creature (power inside reach).
- No digest or golden moves; the existing suite passes unmodified apart from the removed field.
