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

## Result

Creature deaths now drop wand parts as ground pickups with their own violet
glyph, rolled from a separate salted stream so gold and flask drops are
unchanged. Crawlers and bashers drop parts by chance with weighted tiers. No
creature carries a wand yet, so "derived from their wand" is met by a fixed
part loadout per species (spitling, burstback, turretmoth), 1-3 parts, used at
death; `creature-carried-wand-drop` holds the remainder. Collected parts are
carried across levels (cap 24); part pickups on the ground are saved.
rulesVersion 24. Showcase: `wand-part-salvage`.

Unverified or limited:

- A creature kill, part drop and pickup in a real Cave Run was not observed;
  only the sandbox scenario and tests show it.
- Spitling, burstback and turretmoth do not appear in generated caves, so
  normal play yields parts only from crawlers (10% per type) and bashers (20%
  per type).
- Visual check PASS covers the sandbox list, the violet pickups before and
  after collection, and a Cave Run start. Glyph size and legibility were not
  judged and no MP4 frame was opened. Parts from one body overlap into one blob
  that hides most of the gold.
- No part-specific test of falling or pickup expiry. Parts share the live
  pickup cap with gold and flasks and may push out older gold (not measured).
- Collecting a part, or refusing one when full, has no sound or cue.
- Carried parts are lost on reload until `wand-part-save-codec`. Older run
  saves are rejected by rulesVersion 24.
- iPhone and performance were not checked.