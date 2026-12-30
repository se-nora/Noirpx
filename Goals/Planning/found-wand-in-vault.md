---
id: found-wand-in-vault
title: A sealed vault can hold a wand that the player swaps for their own
status: planning
priority: 43
track: noita
depends: [vault-spell-glyph]
blocked-by: []
areas: [sim-rules, spells, worldgen, persistence-core, input-adapters, app-host, rendering, hud, sandbox-scenarios]
runner: claude
complexity: 8
---

## Why
PLAN.md pillar 2 (wands have stats and slot order) and pillar 4. Exploring never
finds a whole wand. `Sources/SimulationCore/Spells/WandFactory.swift` builds only
the starting wand, and `Session/LootDrop.swift` drops gold, a flask fill or a wand
part. A different wand comes from the sanctuary shop or from parts.
`creature-carried-wand-drop` covers wands from kills and waits on the owner.

## Scope
- Cave Run and Daily Run. A level holds at most one found wand, in a sealed vault:
  the lowest placed vault with an odd index that does not hold the spell glyph.
  `player-healing-sources` plans healing ichor for `index % 4 == 0`, so the three
  never share a vault.
- The wand is held until the vault is breached, as `vault-spell-glyph` defines.
  It never ages and is not evicted. It is lost when the level is left.
- Its stats and spells come from the run seed, level and vault index under their
  own salt. Stat ranges start from the shop wands (`SanctuaryShopGenerator`). It
  holds one or more spells from the glyph pool, each affordable with its mana.
- Taking it is a deliberate new action on keyboard, controller and touch. Walking
  over it does nothing. `InputAdapters/InputAction.swift` has no such action.
- Taking swaps: the found wand becomes the active wand and the old one lies in
  its place with its slots, cooldowns and mana. It can be taken back. The number
  of carried wands does not change.
- Assumption, for the owner to overrule: the swap follows the shop rule that a
  bought wand replaces the active wand (`CaveRun.purchaseSanctuaryOffer`). No code
  switches to `wands[1]`, so a wand added there could not be cast.
- Perks follow the held wand, not the one on the ground, as the shop purchase
  path already does for mana regeneration.
- In reach, the HUD shows the key or button and the ground wand's spells and
  stats. The wand is drawn with its own shape.
- Neighbours and non-goals: wand drops from creatures and what happens at 8 wands
  (`creature-carried-wand-drop`, which can reuse this pickup), switching to a
  second wand (`sanctuary-purchase-target-wand`, owner decision), wands in the
  Streamed Run or in structure rooms, scaling strength by level, shuffled wands.

## Acceptance
- [ ] On each daily seed at the app's world size, level 1 holds one found wand at
  a vault centre that holds no glyph. If a seed cannot, the rule is fixed. How
  many vaults the daily seeds place was not measured for this idea.
- [ ] The same seed and level give the same wand.
- [ ] A character touching an intact vault, or pressing take through its wall,
  does not get the wand.
- [ ] After a breach, walking over the wand changes nothing. Take swaps the two
  wands, and take again restores the first one with every field equal.
- [ ] With the faster mana regeneration perk, the held wand is boosted after a
  swap, and repeated swaps do not stack the boost.
- [ ] Save and load before and after a swap keep both wands. A damaged wand record
  is refused. Older saves are refused with the existing version error.
- [ ] A recorded run with a take command replays to the same digest.
- [ ] Lit captures show the wand in its vault and the in-reach panel. The panel
  has a `UICatalog.swift` entry.
- [ ] A showcase scenario breaks a vault, takes the wand and casts from it.

## Result
Not started.
