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

## Result

The streamed world now has deterministic territories. `TerritoryGenerator`
derives at most one 3x3-chunk territory with 4 to 8 waypoints per 4x4-chunk
tile from the run seed, without the simulation RNG or terrain, and never over
the spawn pad room or a sanctuary. Population assigns a planned creature to the
territory holding its spawn chunk while it has fewer than 4 members; the cap
limits membership, not spawning. Rules: `docs/interfaces/world-streaming.md`,
"Territories". Cave Run, the save format, goldens and fingerprints are
unchanged.

No showcase scenario: nothing visible or behavioral changes, because nothing
reads membership yet. It is also not in `appendCreatureDigest`; the first pass
that reads it must fold it in.

QA skipped: no goal area is a QA area, the diff touches no app, presentation or
Metal path, and reviewer APPROVE plus tester PASS give command results for the
acceptance criteria.

Unverified: `checks.sh --full`; performance (membership counting on a region
jump was estimated, not measured); anything on a device. Waypoints are not
checked for walkability and can lie in rock, and path following runs only in
Cave Run (follow-up: `streamed-creature-pathing`). Starting at the spawn pad,
no creature was assigned in the first 300 ticks of the tested seed, because the
pad's tile and nearby tiles hold no territory. Memberships rebuilt after a save
restore can differ from those before it.
