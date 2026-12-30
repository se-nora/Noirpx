---
id: shop-wand-variety
title: Make shop wands differ, and get better with depth
status: todo
priority: 42
complexity: 5
track: noita
depends: [wand-spread-signed-remainder]
blocked-by: []
areas: [spells, persistence-core]
runner: claude
refinement-costs: 4.36
refinement-costs-architect: 1.84
refinement-costs-manager: 2.10
refinement-costs-po: 0.42
---

## Why

PLAN.md pillar 2: wands have stats and slot order. The sanctuary sells three
wands per visit, and they are nearly the same wand.
`SanctuaryShopGenerator.makeWand` varies capacity (3 to 5), cast delay (2 to 7)
and mana (80 to 179). Recharge is always 20, mana regeneration 1, spread 0, each
holds one Firebolt, and the level does not matter. The free starting wand from
`WandFactory` already varies more. With one Firebolt the cast delay has no
effect, and a recharge under the spell's cooldown (30 ticks) has none either, so
shop wands need several spells.

## Scope

- Vary every stat that casting reads: capacity, cast delay, recharge, mana, mana
  regeneration, spread and loaded spells.
- The three offers are three characters: fast (short delays, little mana), deep
  (much mana, slow recharge) and roomy (more slots). Names are internal; no new
  text in the shop.
- Starting table, level 1 to level 8. Both bounds are interpolated with one
  integer rounding rule; higher levels use level 8 (runs are endless and mana is
  a `UInt8`). The numbers may be tuned if the acceptance still holds.

  | Stat | fast | deep | roomy |
  |---|---|---|---|
  | capacity | 3 to 4 | 3-4 to 4-5 | 5 to 6 |
  | cast delay | 3-4 to 1-2 | 6-8 to 4-5 | 5-6 to 3-4 |
  | recharge | 16-20 to 10-12 | 36-44 to 24-30 | 26-32 to 16-22 |
  | mana | 60-80 to 110-130 | 120-150 to 210-250 | 80-100 to 140-170 |
  | regeneration | 1 to 2 | 2 to 3 | 1 to 2 |
  | spread (even) | 2-4 to 0-2 | 0-2 to 0 | 4-6 to 2-4 |
  | spells | 1-2 to 2-3 | 1-2 to 2-3 | 1-2 to 2-3 |

- Spread values are even, because casting uses `spread / 2`. The order after
  `wand-spread-signed-remainder` matters: without that fix, shop wands with
  spread would lean to one side.
- The table lives in a type of its own under `Sources/SimulationCore/Spells/`,
  so `found-wand-swap` can draw vault wands from it. If that goal has merged,
  its vault wands keep drawing from the shared table.
- Loaded spells are distinct, unlocked in this run, known, not modifiers and no
  dearer than the wand's mana, ordered by cooldown, ties by id. If none qualify,
  the wand holds one Firebolt. If `spell-glyph-pickups` has merged, reuse its
  pool definition.
- The character order is shuffled per shop: a reroll keeps the first candidates,
  so a fixed order would never show the third character after one purchase.
- Each wand has its own seeded stream with the price as its last draw, so
  `shop-wand-price` can drop that draw without moving stats. Sub-seeds are not
  offset by the constant the level step uses, or wands repeat across levels.
- Level and unlocked spell ids reach the wand draw; rerolls use the same rule.
  Only wand draws change.
- Wand prices stay a draw from 50 to 200.
- The save layout does not change, because each open offer stores its whole
  wand. `SaveCodec.rulesVersion` goes up by one from its value on `main`,
  because a reroll or the next shop is regenerated. If `streamed-shop-core` has
  merged, its save version goes up too.
- Update what moves with it: the offer digests in `SanctuaryShopRerollTests`,
  version pins and save fixtures, `PLAN.md`, `docs/interfaces/save-format.md`
  and `docs/interfaces/cave-world-and-cave-run.md`. Rewrite the two
  `SanctuaryTests` cases that assert wands ignore the spell pool.
- Non-goals: prices (`shop-wand-price`), showing stats before purchase
  (`shop-wand-readout`), the starting wand, vault wands, wand part flags
  (`wand-part-flag-drops`), a comparison view, the number of offers, which wand
  a purchase replaces (`sanctuary-purchase-target-wand`).

## Acceptance

These tests call the generator only and build no worlds.

- [ ] Over a fixed set of shop seeds and levels 1 to 8, every stat stays in the
  table range of its character and level, and takes more than one value across
  the set. Level 12 uses the level 8 ranges.
- [ ] Every shop has one wand of each character: the fast wand has the shortest
  cast delay and recharge, the deep one the most mana, the roomy one the most
  slots, and each pair differs in at least two stats.
- [ ] The average of each depth-dependent stat is better at level 8 than at
  level 1.
- [ ] Loaded spells are 1 to 3, distinct, unlocked, not modifiers and affordable
  with full mana. An empty unlock list gives one Firebolt.
- [ ] The same seed, level, reroll and unlocked spells give the same wands.
  Across seeds, a reroll after one wand is bought can show any character.
- [ ] Spell, flask and perk offers and prices for a seed equal those from before
  the change, by a digest recorded on unmodified code first.
- [ ] A bought wand casts its loaded spells, and saving and loading an open shop
  keeps every wand exactly. `rulesVersion` is one higher and saves of the
  previous version are refused.
- [ ] `## Result` lists the wands of one level 1 and one level 8 shop, and names
  the showcase scenario or says why none fits (the sandbox holds no sanctuary,
  so the generator tests are the evidence).

## Result

Written at delivery.
