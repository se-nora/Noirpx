---
id: shop-wand-variety
title: Make shop wands differ, and get better with depth
status: planning
priority: 42
complexity: 5
track: noita
depends: []
blocked-by: []
areas: [spells, persistence-core, hud]
runner: claude
---

## Why

PLAN.md pillar 2: wands have stats and slot order. The sanctuary sells three
wands per visit, and they are nearly the same wand.
`SanctuaryShopGenerator.makeWand` varies capacity (3 to 5), cast delay (2 to 7)
and mana (80 to 179). Recharge is always 20, mana regeneration always 1, spread
always 0, and each holds one Firebolt. The level does not matter. The free
starting wand from `WandFactory` varies more: 1 to 3 spells, recharge 10 to 30,
regeneration 1 to 2, spread 0 to 2. So 50 to 200 gold rarely buys a new way to
play.

## Scope

- Shop wands also vary in recharge, mana regeneration, spread and loaded spells.
- Each of the three offers has a clear character. Assumption, first cut: a fast
  one (short delays, less mana), a deep one (much mana, slow recharge) and a
  roomy one (more slots). Names are internal; no new text in the shop.
- Ranges improve with the level the sanctuary follows, up to a fixed maximum.
  They are one table in one place, which `found-wand-swap` can use for vault
  wands.
- A wand holds 1 to 3 different projectile spells from the spells unlocked in
  this run, each affordable with its full mana. With nothing suitable unlocked
  it holds a Firebolt as today. Modifiers are left out for now.
- Only the wand stream changes. Spell, flask and perk offers and their prices
  stay the same for the same seed. Rerolled shops use the same rule.
- Wand prices stay a draw from 50 to 200 here; `shop-wand-price` changes them.
- Values stay inside the save limits. The save layout does not change, because
  each open offer already stores its whole wand. `SaveCodec.rulesVersion` goes
  up by one from its value on `main`. If `streamed-shop-core` has merged, its
  save version goes up too, as that goal states.
- Non-goals: prices, the starting wand, vault wands (`found-wand-swap`), wand
  part flags (`wand-part-flag-drops`), a comparison view, the number of offers,
  which wand a purchase replaces (`sanctuary-purchase-target-wand`).

## Acceptance

- [ ] Over a fixed set of shop seeds and all levels, every stat stays in its
  table range, and each stat takes more than one value.
- [ ] In every shop the three wands differ in at least two stats from each other.
- [ ] The average of each depth-dependent stat is better on the last level than
  on the first, over that set.
- [ ] Every loaded spell is unlocked in that run and costs no more than the
  wand's mana. A run with no suitable spell gets a Firebolt.
- [ ] The same seed, level, reroll and unlocked spells give the same wands.
- [ ] Spell, flask and perk offers equal those from before the change.
- [ ] A bought wand casts its loaded spells, and saving and loading an open shop
  keeps every wand exactly.
- [ ] Catalog pictures of the shop on an early and a late level show the
  different stats without cut-off text on the Mac and phone layouts.
- [ ] `## Result` says why there is no showcase scenario if the sandbox still
  cannot hold a sanctuary. The catalog pictures are the evidence then.

These tests call the generator only and build no worlds.
