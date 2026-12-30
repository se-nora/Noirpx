---
id: structure-room-spell-glyph
title: Some structure rooms in the Streamed Run hold a spell to collect
status: todo
priority: 46
epic: spells-and-wands
depends: [spell-glyph-pickups, world-biome-structure-templates-open-access]
blocked-by: []
areas: [sim-rules, streaming, worldgen, persistence-core, sandbox-scenarios]
runner: claude
complexity: 6
refinement-costs: 3.74
refinement-costs-architect: 1.34
refinement-costs-manager: 2.14
refinement-costs-po: 0.26
---

## Why
PLAN.md pillar 4 (distinct places in a descent) and pillar 2. The planned Streamed
structure rooms (`world-biome-structure-templates-open-access`) and the second
motif exclude loot, chests and special creatures, so a room is scenery with no
reason to go in. `vault-spell-glyph` places spells in Cave Run only, and
`streamed-sealed-vaults` holds gold only.

## Scope
- Streamed Run only.
- A fixed share of walkable structure rooms (named constant, first value one in
  four, not playtested) holds one spell glyph on the room floor.
- Whether a room holds one, which spell and which floor cell are a pure function
  of the world seed and the room's place. The generator gives the session the
  rooms it needs for this.
- The glyph is not an entry in the streamed pickup list, which holds gold only
  today, ages, drops the oldest first and ignores chunk residency. It is live
  while its chunk is resident and it has not been taken.
- The only saved state is which rooms' glyphs were taken, at most one bit per
  room (compare the `usedSanctuaries` bitmask). The streamed save format version
  goes up by one from its value on `main`, and older saves are refused.
- The spell comes from the `spell-glyph-pickups` pool, and collecting follows its
  rules: lowest empty slot of the active wand, and the glyph stays if full.
  Drawing is the one from that goal.
- The glyph stays at its cell when the floor under it is dug away, so revisit and
  reload need no stored position.
- Room terrain and layouts do not change.
- A showcase scenario.
- Does not need `vault-spell-glyph`: it shares no placement or holding rule.
- Neighbours and non-goals: chests or containers, gold, wands, parts or flasks in
  rooms, special creatures, new room motifs
  (`world-biome-structure-templates-second-motif`), overworld landmarks, hidden
  vaults (`streamed-sealed-vaults`), a new pickup look.

## Acceptance
- [ ] On each daily seed, at least one room holds a glyph, and the selected rooms
  and spells match when tiles are generated in a different order and with a
  different worker count.
- [ ] Rooms that are not selected hold no glyph.
- [ ] Every selected glyph sits on open floor inside its room when the room is
  generated, reachable from the ceiling opening.
- [ ] After the floor is dug away the glyph stays at its cell, can still be
  collected, and is in the same place after unload, save and load.
- [ ] A collected glyph stays gone after eviction and revisit, and after save and
  load. An uncollected one is present once after the same steps.
- [ ] With a full wand the glyph stays and is not marked taken. It outlives the
  creature drop lifetime and more than the live pickup limit of later drops.
- [ ] The taken-room record round-trips byte for byte. A set entry for a place
  without a glyph room is refused.
- [ ] Room terrain digests are unchanged.
- [ ] A lit headless capture shows the glyph in a room, opened and described.
- [ ] A showcase scenario walks into a room, collects the glyph and casts it.

## Result
Not started.
