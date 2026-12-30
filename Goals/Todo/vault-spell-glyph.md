---
id: vault-spell-glyph
title: Some sealed vaults hold a spell to dig out
status: todo
priority: 39
complexity: 5
epic: spells-and-wands
depends: [spell-glyph-pickups, boss-arena-daily-seeds]
blocked-by: []
areas: [sim-rules, worldgen, persistence-core, sandbox-scenarios]
runner: claude
refinement-costs: 4.28
refinement-costs-architect: 2.06
refinement-costs-manager: 1.68
refinement-costs-po: 0.54
---

## Why
PLAN.md pillar 1 and pillar 2. Cave Run buries up to 10 sealed vaults per level
(`VaultGenerator`), and each holds only gold or magic liquid cells. Breaking into
rock never finds anything that changes how the player fights.

## Scope
- `SealedPocket` records its generation index, because vaults that find no place
  are skipped and the list closes up.
- A level's vaults with `index % 4 == 2` each hold one spell glyph at their
  centre. If none is placed, the highest placed index with `index % 4 != 0` holds
  it. `player-healing-sources` takes `index % 4 == 0`, so the two never share a
  vault. Named constants, not playtested.
- Reward cells and terrain generation do not change.
- The spell comes from the `spell-glyph-pickups` pool, picked from the `CaveRun`'s
  own seed, level and vault index under its own salt.
- Glyphs are placed in the generating initialiser, before any creature can drop
  loot. Restore does not place them. A vault glyph never ages or is evicted,
  before or after release.
- Held: while the glyph is at the vault centre and every wall cell still blocks
  the character, it neither falls nor can be collected. A vault is breached when
  any wall cell no longer blocks the character, whatever caused it. This is read
  from the current cells and not saved. (Without it a glyph in magic liquid would
  sink, and the gold magnet would collect it through the one-cell wall.)
- Once breached it falls and is collected like any pickup, including through a
  remaining wall within reach.
- The glyph is visible while the vault is intact and on screen, with no new reveal
  effect.
- Cave Run and Daily Run: as above. Streamed Run has no vaults, so nothing changes
  there.
- Raise the Cave Run rules version by one. Older saves are refused.
- Showcase: layouts can declare a vault and `CaveRun.authored` takes it (authored
  worlds have none today). The character breaks the wall and collects the glyph
  into an empty slot.
- Docs: `cave-world-and-cave-run.md` (sealed vaults, pickups), `save-format.md`
  (rules version).
- Out of scope: chests or containers, wand parts or flasks in vaults, vaults in
  the Streamed Run or the overworld (`world-overworld-biomes`), healing ichor
  (`player-healing-sources`), loot in structure rooms.

## Acceptance
- [ ] On each daily seed at the app's world size, level 1 holds at least one vault
  glyph, at the centres of exactly the vaults the rule above selects.
- [ ] A unit test of the selection rule covers: indices 2 and 6 placed, only one
  of them placed, neither placed (fallback), and only `index % 4 == 0` placed (no
  glyph).
- [ ] The same seed and level give the same vaults and spells. A level-2 run
  places its own.
- [ ] A character touching each outside face of an intact vault does not collect
  the glyph, with and without the gold magnet, for a gold and a magic liquid
  vault. This includes a gold vault whose reward cells the magnet has taken.
- [ ] Removing one wall cell releases the glyph: it falls in magic liquid, and the
  character collects it under the `spell-glyph-pickups` rules. With a full wand it
  stays.
- [ ] An uncollected glyph, before and after a breach, outlives
  `PickupEntity.lifetimeTicks` and more than `maxLivePickups` later drops.
- [ ] Save and load before the breach, after it and after the collect give one,
  one and no glyph.
- [ ] A lit capture with the character nearby shows the glyph in an intact vault,
  opened and described.
- [ ] The showcase test asserts the breach and the collect within its time box.

## Result

Written at delivery.
