---
id: vault-spell-glyph
title: Some sealed vaults hold a spell to dig out
status: planning
priority: 39
complexity: 4
track: noita
depends: [spell-glyph-pickups]
blocked-by: []
areas: [sim-rules, worldgen, persistence-core]
runner: claude
---

## Why
PLAN.md pillar 1 and pillar 2. Cave Run buries up to 10 sealed vaults per level
(`VaultGenerator`), and each holds only gold or magic liquid cells. Breaking into
rock never finds anything that changes how the player fights.

## Scope
- Vaults with `index % 4 == 2` also hold one spell glyph at their centre
  (named constants `spellVaultStride = 4`, `spellVaultOffset = 2`, not
  playtested). `player-healing-sources` takes `index % 4 == 0`, so the two never
  share a vault.
- The reward cells stay as they are. Terrain generation does not change.
- The spell comes from the `spell-glyph-pickups` pool, picked by run seed, level
  and vault index under its own salt.
- A vault glyph is placed once, when the level is built. It never ages and is
  never evicted. Loading a save does not place it again.
- It stays at the vault centre until the vault is breached. Other pickups fall
  (`CaveRun.advancePickups`), and in a magic liquid vault a glyph would sink to
  the floor, where the gold magnet's reach of 2 collects it through the one-cell
  wall.
- The glyph is visible from outside the rock or once the character is near, so
  there is a reason to dig.
- Cave Run and Daily Run: as above. Streamed Run: it has no vaults, so nothing
  changes there.
- Bump `SaveCodec.rulesVersion`.
- Showcase: a new scenario where the character blasts open a vault and takes the
  glyph.
- Out of scope: chests or containers, wand parts or flasks in vaults, vaults in
  the Streamed Run or the overworld (`world-overworld-biomes`), healing ichor
  (`player-healing-sources`), loot in structure rooms.

## Acceptance
- [ ] On each daily seed, level 1 holds one glyph at the centre of every placed
  vault with `index % 4 == 2`, at least one in all, and no glyph in other vaults.
- [ ] The same seed and level give the same vaults and spells.
- [ ] A character touching any outside face of an intact vault does not collect
  the glyph, with and without the gold magnet perk, for a gold and a magic liquid
  vault.
- [ ] After the vault is breached the character collects it under the rules of
  `spell-glyph-pickups`.
- [ ] An untouched vault glyph is still there after more than
  `PickupEntity.lifetimeTicks` ticks and after `maxLivePickups` is exceeded.
- [ ] Save and load keep an uncollected glyph once and never restore a collected
  one.
- [ ] A headless capture shows the glyph in its vault with the character nearby.
- [ ] The showcase scenario asserts the breach and the collect.

## Result

Written at delivery.
