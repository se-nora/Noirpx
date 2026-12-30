---
id: shop-wand-price
title: Price shop wands by what they can do
status: planning
priority: 43
complexity: 3
track: noita
depends: [shop-wand-variety]
blocked-by: []
areas: [spells, persistence-core, hud]
runner: claude
---

## Why

Gold is what a run earns from fights and digging, so spending it should be a
decision. In `SanctuaryShopGenerator.makeWand` the price is a separate random
draw from 50 to 200, so the weakest wand on the shelf can cost the most. A
player who learns to read wand stats gains nothing from it.

## Scope

- The price of a wand is a pure integer function of its capacity, cast delay,
  recharge, mana, regeneration, spread and loaded spells. No random part.
- The range stays 50 to 200. The best wand of the table in `shop-wand-variety`
  costs near the top, the weakest near the bottom.
- A better value in any one stat never lowers the price. A loaded spell adds to
  it by its mana cost.
- The weights are named constants in one place.
- Rerolled shops use the same function. Spell, flask and perk offers do not
  change. An open shop in a save keeps its stored prices.
- `SaveCodec.rulesVersion` goes up by one from its value on `main`. If
  `streamed-shop-core` has merged, its save version goes up too.
- Non-goals: prices of spells, flasks and perks. Every modifier spell has mana
  cost 0 and cooldown 0, so spells have no usable measure of worth yet. Also no
  discounts, no selling, no change to gold income or reroll cost.

## Acceptance

- [ ] For each stat, a test improves only that stat step by step and the price
  never falls. Over the whole range of the stat it rises at least once.
- [ ] Two wands with equal stats and spells cost the same.
- [ ] Over a fixed set of shop seeds and all levels every price is in 50 to 200,
  and both the lower and the upper third of the range occur.
- [ ] Spell, flask and perk offers equal those from before the change.
- [ ] A saved open shop loads with the prices it was saved with.
- [ ] `## Result` compares the average wand price per level before and after
  with the gold a run can have by then, and names the source of that gold
  figure.
- [ ] A catalog picture of the shop shows the three wands with prices in the
  order of their stats.

These tests call the generator only and build no worlds.
