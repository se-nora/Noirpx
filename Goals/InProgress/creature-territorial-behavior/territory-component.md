---
id: territory-component
title: Territory component and deterministic territory generation
status: inprogress
priority: 25
complexity: 5
track: noita
depends: [creature-pathfinding-unblock]
blocked-by: []
areas: [creature-ai, entities]
runner: claude
group: creature-territorial-behavior
---

## Why

TerritoryComponent is the foundation for patrol, aggro, and infighting. Territory centers and waypoints must be derived from the world seed + chunk coordinates so behavior is deterministic and replay-stable without consuming the simulation RNG.

## Scope

- `TerritoryComponent` struct: center (ChunkPosition), radius (chunks), patrol waypoints ([CellPosition], 4-8 per territory)
- `TerritoryGenerator`: derives territory centers and waypoints from seed + chunk coords using SplitMix64 (consistent with `CreatureSpawn` RNG approach)
- Territory assignment at creature spawn: each spawned creature is assigned to a territory based on spawn position
- Territory caps: max creatures per territory, enforced at spawn
- No territory overlaps the spawn pad or sanctuary
- Reads published snapshot; never mutates terrain

Out of scope: patrol movement logic (see territorial-patrol), aggro chase (see territorial-aggro), infighting (see creature-factions-and-packs).

## Acceptance

- [ ] Same seed produces identical territories across runs (deterministic)
- [ ] No territory center or waypoint lies inside the spawn pad or sanctuary
- [ ] Creature spawn assignment respects per-territory creature caps
- [ ] `TerritoryComponent` is `Sendable` and `Equatable`
- [ ] `swift test --parallel -c release` passes for new tests
- [ ] Xcode macOS Debug build succeeds
