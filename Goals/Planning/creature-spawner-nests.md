---
id: creature-spawner-nests
title: Creature spawner nests
status: planning
priority: 43
track: noita
depends: [creature-splitting-summons, creature-roster-breadth]
blocked-by: []
areas: [entities]
---

## Why
Nests emit waves of creatures and respect a population cap, stopping when destroyed. Creates escalation zones players must prioritize destroying.

## Scope
- `SpawnerNest` entity type with spawn timer and capped spawn count
- Nests spawn creatures from a configured roster up to `maxAliveCreatures` cap
- Nest is destructible; when destroyed, stops spawning
- Deterministic spawn timing from run seed
- Nest placement validation (within world bounds, not overlapping character/live creatures)

## Acceptance
- [ ] Nest spawns configured creatures at deterministic intervals
- [ ] Spawn stops when alive count reaches maxAliveCreatures cap
- [ ] Nest destroyed → no further spawns from that nest
- [ ] Nest placement rejects OOB and overlap with character/live creatures
- [ ] Deterministic replay: same seed = same spawn sequence
