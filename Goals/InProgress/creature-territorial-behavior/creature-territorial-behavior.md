---
id: creature-territorial-behavior
title: Creature territorial behavior: patrol and defend
status: inprogress
priority: 25
complexity: 3
track: noita
depends: [creature-pathfinding-unblock, territory-component, territorial-patrol, territorial-aggro]
blocked-by: []
areas: [creature-ai, entities]
group: creature-territorial-behavior
---

## Why

Implements project owner feedback: "world feel more alive as things happen when player is there" and "prioritize close chunks, update far chunks on demand." Patrol and defence are emergent, chunk-local, parallelizable, and builds on `creature-pathfinding-unblock` (chunk-grid A* chase and waypoints). Simpler than full factions system, higher surprise factor than static traps.

## Scope

- `TerritoryComponent` for creatures: center (ChunkPosition), radius (chunks), patrol waypoints (4-8 per territory)
- Patrol behavior: creatures follow waypoints when player > 2 chunks away
- Aggro radius: chase player when inside territory
- Spawn weight tuning: territories don't overlap excessively, capped creatures per territory
- Deterministic: territory centers and waypoints derived from world seed + chunk coords
- Reads published snapshot; never mutates terrain

Sub-goals (must all merge before this parent dispatches):
- `territory-component` — TerritoryComponent struct + deterministic territory generation from seed
- `territorial-patrol` — patrol waypoint-following when player is far
- `territorial-aggro` — aggro-radius chase when player enters territory

Out of scope: infighting and the faction system (`creature-factions-and-packs`), boss arenas, social behaviors, quest-giving NPCs.

## Acceptance

- [ ] All three sub-goals merged: territory-component, territorial-patrol, territorial-aggro
- [ ] Creatures patrol territory when player > 2 chunks away (deterministic waypoints)
- [ ] No sim-thread contention with pathfinding (per-tick path search capped)
- [ ] Deterministic replay: same seed + inputs = identical territory behavior
- [ ] Spawn distribution respects territory caps; no territory overlaps spawn pad or sanctuary
- [ ] `swift test --parallel -c release` passes
- [ ] Xcode macOS Debug build succeeds
