---
id: creature-splitting-summons
title: Splitting bodies, nests, and summoners
status: inprogress
priority: 44
track: noita
depends: [creature-species-framework, creature-attack-archetypes, creature-spawn-ecology]
blocked-by: []
areas: [entities]
---

## Why
Noita's slimes split, nests emit waves, and summoners create minions. These create escalation and reward target prioritization; Noirpx death is always a full stop.

## Scope
Add split-on-death species that become smaller bodies with lower health and loot, spawner nests that emit a capped number of creatures, and summoner species that call temporary minions. Use deterministic ids from the run seed and a per-level population cap so chains terminate. Nests are destructible and stop spawning when destroyed.

## Acceptance
- Split species produce the configured number and size of children exactly once, with no duplicate loot. - Nests respect a population cap and stop when destroyed; summoners expire their minions after a fixed duration. - No split/summon chain can grow the population without bound. - Deterministic replay covers split, nest, and summon sequences.
