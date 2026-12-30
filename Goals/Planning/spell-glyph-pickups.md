---
id: spell-glyph-pickups
title: Creatures sometimes drop a spell the player can pick up
status: planning
priority: 38
complexity: 7
track: noita
depends: [run-owns-wand]
blocked-by: []
areas: [sim-rules, spells, persistence-core, streaming, rendering]
runner: claude
---

## Why
PLAN.md pillar 2 (spellcraft). A kill can leave gold, a flask fill or a wand part
(`LootDrop`), never a spell. A new spell comes from crafting or the Cave Run
sanctuary shop, so a level holds nothing that changes what the wand does, and a
normal Streamed Run gives no new spell except through crafting.

## Scope
- A new drop kind, the spell glyph: one spell, named by its blueprint id.
- Its own seeded roll with its own salt, as wand parts have, so gold, flask and
  part results stay as they are. It follows them in the drop list and takes only
  room left under `maxDropsPerDeath`. Named constant
  `spellGlyphDropPerMille = 60` for every creature kind, not playtested.
- Pool: every `RecipeRegistry` spell that can be cast on its own. No modifier and
  no payload modifier.
- Collecting (walk over it, same reach as other pickups): the spell goes into the
  first empty slot of the casting wand. The active slot, the other slots'
  cooldowns and the mana do not change. With no empty slot the glyph stays on the
  ground. It never overwrites a spell.
- A glyph ages and is evicted like other creature drops.
- Cave Run and Daily Run: as above.
- Streamed Run: the same roll and the same collect rule. Its pickup list keeps
  gold only today and must also keep glyphs. Flask and part drops stay discarded.
- Drawn with its own glyph and colour, one colour for all spells.
- Bump `SaveCodec.rulesVersion` and the streamed save format version.
- Showcase: a new scenario where a creature dies, the character collects the
  glyph and casts it.
- Out of scope: glyphs placed in the world (`vault-spell-glyph`), a pickup cue or
  name popup (`wand-part-pickup-cue` covers parts only), dropping a whole wand
  (`creature-carried-wand-drop`), shop offers (`streamed-shop-core`), freeing a
  slot during play.

## Acceptance
- [ ] The same run seed, creature id and death tick give the same drop list.
  A pinned sample of deaths keeps its previous gold, flask and part entries.
- [ ] A test walks the whole pool: every entry casts on its own, and no modifier
  or payload modifier is in it.
- [ ] A collected glyph fills the first empty slot and leaves the active slot,
  other cooldowns and mana unchanged. The new spell can be cast.
- [ ] With a full wand the glyph stays, no slot changes, and it ages out.
- [ ] A live glyph and a collected spell survive save and load in both runs.
  Older saves follow the version policy.
- [ ] In a Streamed Run a creature death can drop a glyph and the character can
  collect it.
- [ ] A headless capture shows a glyph that is distinct from gold, flask and part.
- [ ] The showcase scenario asserts the collect and the cast within its time box.

## Result

Written at delivery.
