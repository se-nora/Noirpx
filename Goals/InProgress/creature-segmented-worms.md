---
id: creature-segmented-worms
title: Multi-segment burrowers that tunnel through terrain
status: inprogress
priority: 43
track: noita
depends: [creature-species-framework, creature-mobility-archetypes]
blocked-by: []
areas: [entities]
---

## Why
Noita's worms are moving terrain events: they tunnel through rock, have segmented bodies, and force the player to move. Noirpx has no burrowing creature and no body that spans more than one collision box.

## Scope
Add a segmented creature body with a head and following segments, each with its own collision and contact damage. The head tunnels through materials by hardness, with small and large size tiers and per-tick terrain-write caps. Segments follow the head's trail and can be blocked or left behind. Route terrain removal through the existing command path and keep the creature bounds-safe.

## Acceptance
- A small worm tunnels through sand and soft rock but is blocked by hard rock; a large worm tunnels through hard rock. - Segments follow the head, deal contact damage, and never occupy the same cell twice. - Terrain writes are capped per tick and per worm, and the world cannot be fully consumed by one worm. - Deterministic replay and a steady tick-time benchmark pass.

## Result
Implemented segmented burrowing worms in SimulationCore only:

- **BurrowerStepper.swift** (new): head digs into diggable terrain ahead, reverses at non-diggable terrain like a wall; `canStand` always true (worms never surface), `deathRule` only when trapped in undiggable solid.
- **Material.swift**: added `hardness` (crystal 255, others from MaterialBehavior), `isPassThrough`, `isDiggable(mat, digPower:)`.
- **CreatureSpecies.swift**: added `digPower`, `segmentCount`, `segmentContactDamage` fields; added `smallWorm` (digPower 60, 8 segments, contact dmg 1) and `largeWorm` (digPower 90, 20 segments, contact dmg 2); catalog now 17 species.
- **Creature.swift**: added `WormSegment`, `SegmentedBody` (trail-following segments), `segmentedBody` property, `TickResult.excavations`/`contactCells`; worm advance path excavates head cell and advances segment trail; contact damage from overlapping segments.
- **CaveRun.swift**: added `wormExcavationTotals`, `globalExcavatedCells`, `maxGlobalExcavations` (= max(0, initialNonEmpty - worldCellCount/2)), per-tick cap (3 excavations/worm), per-worm total (5000), addCreature API.
- **MovementStepperFactory.swift**: added `.burrower` case returning `BurrowerStepper(digPower:)`.
- **Bug fix**: removed early `return result` in `Creature.advance()` that made lava/fire/acid material damage unreachable dead code.
- **Tests**: updated `CreatureSpeciesTests` count from 15 to 17; added digPower/segmentCount/segmentContactDamage to test species construction.

Verification: `swift test --parallel -c release` green except 2 pre-existing `CrawlerTests` failures (expect 5–7 creatures, got 2 — fails on base too, unrelated to this goal).
