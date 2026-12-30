---
id: spell-glyph-pickups
title: Creatures sometimes drop a spell the player can pick up
status: todo
priority: 38
complexity: 7
epic: spells-and-wands
depends: [run-owns-wand, wand-edit-sends-rearrangement]
blocked-by: []
areas: [sim-rules, spells, spell-system, persistence-core, streaming, rendering]
runner: claude
refinement-costs: 4.28
refinement-costs-architect: 2.06
refinement-costs-manager: 1.68
refinement-costs-po: 0.54
---

## Why
PLAN.md pillar 2 (spellcraft). A kill can leave gold, a flask fill or a wand part
(`LootDrop`), never a spell. A new spell comes from crafting or the Cave Run
sanctuary shop, so a level holds nothing that changes what the wand does, and a
normal Streamed Run gives no new spell except through crafting.

## Scope
- A new drop kind, the spell glyph: `LootDrop.spell(blueprintId:)`.
- One roll per death from the per-death loot seed XOR its own salt. Gold, flask
  and part results do not change. It comes last in the drop list and only if the
  list is below `maxDropsPerDeath`.
- Named constant `spellGlyphDropPerMille = 60` for every creature kind that has a
  loot table, not playtested. Species whose loot table is `LootTable.none` (worms,
  splitters, summoned minions) never drop one. In Cave Run, uncredited deaths
  (boss adds, death of age) drop none.
- Pool: every `RecipeRegistry` spell that casts on its own, taken from the
  registry in its order so new spells join it. No modifier or payload modifier.
  There is no spell unlock state, so a glyph neither needs one nor changes one.
- Collecting (same reach as other pickups): the spell goes into the lowest-index
  empty slot of the run's active wand with cooldown 0. The active slot, other
  cooldowns, mana and cast state do not change. With no empty slot the glyph
  stays. It never overwrites a spell, so `Wand.slotIndexForNewSpell` is not used.
  The secondary wand is not filled.
- The spell joins the wand's firing sequence, even if the wand cannot afford it.
  Pickup is automatic and no spell is excluded as harmful. Not playtested.
- A glyph falls, ages and is evicted like other creature drops.
- Streamed Run: same chance, salt, pool and collect rule. Parts are not rolled
  there, so they take no room. Rename `StreamedGold` to match what it holds.
  Flask drops stay discarded.
- Saves: Cave Run gets a new drop kind (4 if still free) with the blueprint id.
  The streamed pickup entry gets a kind and an id, and its size limits change.
  Both reject an id outside the pool. Raise the Cave Run rules version and the
  streamed format version by one from their current values. Older saves are
  refused.
- Drawn with its own shape and one colour for all spells, not another 2x2 block.
  If it cannot be read at the game's ambient light, it gets a small light source.
- Showcase: a creature dies, the character collects the glyph and casts it. The
  wand is assembled from `wandParts` so it has an empty slot.
- Docs: `cave-world-and-cave-run.md`, `world-streaming.md`, `save-format.md`,
  `snapshots-digest.md`, `spells-crafting.md`, the PLAN.md loot passage.
  Re-record scenario fingerprints that move, and name them in Result.
- Out of scope: glyphs placed in the world (`vault-spell-glyph`), a pickup cue or
  name popup (`wand-part-pickup-cue` covers parts only), dropping a whole wand
  (`creature-carried-wand-drop`), shop offers (`streamed-shop-core`), freeing a
  slot during play.

## Acceptance
- [ ] The same run seed, creature id and death tick give the same drop list. A
  pinned sample keeps its gold, flask and part entries. One pinned death drops a
  glyph.
- [ ] No glyph from a `LootTable.none` species, a boss add or a death of age, and
  none when the list already holds `maxDropsPerDeath` drops.
- [ ] The pool equals the registry recipes without `.isModifier`. Each one, alone
  in a wand with enough mana, fires.
- [ ] A collected glyph fills the lowest empty slot. The active slot, other
  cooldowns, mana and cast state are unchanged. An affordable spell then fires in
  its turn.
- [ ] With a full wand no slot changes, and the glyph stays until it ages out. If
  a slot is freed first, it is collected.
- [ ] In both runs a live glyph and a collected spell survive save and load. An
  unknown id and a modifier id are refused on encode, decode and restore. An older
  version is refused with the existing version error.
- [ ] In a Streamed Run a death drops a glyph and the character collects it. A
  step that throws changes neither pickups nor wand.
- [ ] A lit capture at the game's ambient light, opened and described, shows
  glyph, gold, flask and part, all distinct. A test pins the different shape.
- [ ] A headless capture after the collect shows the new spell in the wand slot
  strip, in Cave Run and in Streamed Run.
- [ ] The showcase test asserts the drop, the collect and the cast within its time
  box.

## Result

Written at delivery.
