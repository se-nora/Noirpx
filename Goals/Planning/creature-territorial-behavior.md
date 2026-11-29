---
id: creature-territorial-behavior
title: Creature territorial behavior: patrol, defend, infight
status: planning
priority: 25
track: noita
depends: [creature-ai-pathfinding]
blocked-by: []
areas: [creature-ai]
---

## Why

Implements project owner feedback: "world feel more alive as things happen when player is there" and "prioritize close chunks, update far chunks on demand." Patrol/defend/fight-each-other is emergent, chunk-local, parallelizable, and builds on ready `creature-ai-pathfinding`. Simpler than full factions system, higher surprise factor than static traps.

## Scope

- `TerritoryComponent` for creatures: center (ChunkPosition), radius (chunks), patrol waypoints (4-8 per territory)
- Patrol behavior: creatures follow waypoints when player > 2 chunks away
- Aggro radius: chase player when inside territory
- Faction-less infighting: different creature species attack each other on proximity (uses existing `CreatureSpecies` catalog, `DamageType`, `Creature.advance`)
- Spawn weight tuning: territories don't overlap excessively, capped creatures per territory
- Deterministic: territory centers and waypoints derived from world seed + chunk coords
- Reads published snapshot; never mutates terrain

Out of scope: full faction system (`creature-factions-and-packs`), boss arenas, social behaviors, quest-giving NPCs.

## Acceptance

- [ ] Creatures patrol territory when player > 2 chunks away (deterministic waypoints)
- [ ] Creatures of different species attack each other on proximity (observable in sim)
- [ ] No sim-thread contention with pathfinding (per-tick path search capped)
- [ ] Deterministic replay: same seed + inputs = identical territory behavior
- [ ] Spawn distribution respects territory caps; no territory overlaps spawn pad or sanctuary
- [ ] `swift test --parallel -c release` passes
- [ ] Xcode macOS Debug build succeeds