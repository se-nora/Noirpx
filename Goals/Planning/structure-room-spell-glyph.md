---
id: structure-room-spell-glyph
title: Some structure rooms in the Streamed Run hold a spell to collect
status: planning
priority: 46
track: noita
depends: [spell-glyph-pickups, world-biome-structure-templates-open-access]
blocked-by: []
areas: [sim-rules, streaming, persistence-core, sandbox-scenarios]
runner: claude
complexity: 6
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
- Which rooms hold one, and which spell, depend only on the world seed and the
  room's place. Visit order, residency and worker count do not change them.
- The spell comes from the `spell-glyph-pickups` pool, and collecting follows its
  rules: lowest empty slot of the active wand, and the glyph stays if full.
- A room glyph does not age, is not evicted by creature drops and does not take
  room from them.
- At most one live glyph exists per room. A collected glyph never returns,
  including after the room is unloaded, revisited, saved or loaded. The stored
  record is bounded by the number of rooms in the world.
- An uncollected glyph is there again when its room is loaded again.
- Room terrain and layouts do not change. The streamed save format version goes
  up, and older saves are refused.
- Neighbours and non-goals: chests or containers, gold, wands, parts or flasks in
  rooms, special creatures, new room motifs
  (`world-biome-structure-templates-second-motif`), overworld landmarks, hidden
  vaults (`streamed-sealed-vaults`), a new pickup look.

## Acceptance
- [ ] On each daily seed, at least one room holds a glyph, and the selected rooms
  and spells match when tiles are generated in a different order and with a
  different worker count.
- [ ] Rooms that are not selected hold no glyph.
- [ ] Every selected glyph sits on open floor inside its room, reachable from the
  ceiling opening.
- [ ] A collected glyph stays gone after eviction and revisit, and after save and
  load. An uncollected one is present once after the same steps.
- [ ] With a full wand the glyph stays. It outlives the creature drop lifetime and
  more than the live pickup limit of later drops.
- [ ] The taken-room record round-trips byte for byte. An entry that names no room
  is refused.
- [ ] Room terrain digests are unchanged.
- [ ] A lit headless capture shows the glyph in a room, opened and described.
- [ ] A showcase scenario walks into a room, collects the glyph and casts it.

## Result
Not started.
