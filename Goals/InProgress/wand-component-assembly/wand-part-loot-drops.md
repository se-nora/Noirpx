---
id: wand-part-loot-drops
title: Creature loot tables emit wand parts (core/grip/emitter)
status: inprogress
priority: 40
complexity: 5
track: noita
depends: [creature-corpse-loot-carry, wand-part-types-and-stats]
blocked-by: []
areas: [entities]
runner: claude
group: wand-component-assembly
---

## Why

Noita creatures drop wand parts that players collect and assemble. creature-corpse-loot-carry adds corpses, loot tables, and carried wands. This goal extends loot tables to include wand parts so players acquire parts through combat.

## Scope

**Loot table extensions (SimulationCore/Session/):**
- Extend existing loot table system (from creature-corpse-loot-carry) with wand part entries
- `WandPartDropEntry`: `partType: WandPartType`, `tierWeights: [UInt8: Int]` (weighted random tier selection), `dropChance: Double` (0.0-1.0)
- Humanoid creatures have wand part drops in their loot tables
- Wand-carrying creatures drop their wand's parts on death (deterministic decomposition matching the wand's stats)

**Determinism:**
- Same seed + same creature → identical part drops
- Tier selection uses creature's RNG stream (not global Simulation.randomState)
- Drop counts capped per creature (max 3 parts)

**Integration with creature-corpse-loot-carry:**
- Loot tables defined per creature species
- Wand parts appear alongside gold/flask drops in corpse footprint
- Player picks up parts into carried inventory (inventory model out of scope — parts stored on character for assembly)

**Tests:**
- Drop table determinism across seeds
- Wand-carrying creature drops parts matching its wand stats
- Drop caps respected (max 3 parts per corpse)

## Acceptance

- Loot tables include wand part entries with type/tier weights
- Wand-carrying creatures drop 1-3 parts derived from their wand
- Same seed + inputs → identical part drops (deterministic replay)
- Tests pass: `swift test --parallel -c release`

## Non-Goals

- Player inventory UI (parts held on character for assembly)
- Part visuals on corpse/ground
- Assembly logic (belongs to wand-assembly-core — subsumed by wand-part-types-and-stats)