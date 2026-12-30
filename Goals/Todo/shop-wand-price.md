---
id: shop-wand-price
title: Price shop wands by what they can do
status: todo
priority: 43
complexity: 3
track: noita
depends: [shop-wand-variety]
blocked-by: []
areas: [spells, persistence-core]
runner: claude
refinement-costs: 4.36
refinement-costs-architect: 1.84
refinement-costs-manager: 2.10
refinement-costs-po: 0.42
---

## Why

Gold is what a run earns from fights and digging, so spending it should be a
decision. In `SanctuaryShopGenerator.makeWand` the price is a separate random
draw from 50 to 200, so the weakest wand on the shelf can cost the most, and the
average is the same at every level.

## Scope

- The price of a wand is a pure integer function of its capacity, cast delay,
  recharge, mana, mana regeneration, spread and loaded spells. No random part
  and no level term. It is clamped to 50 to 200.
- The weights are named constants in one place. Starting shape, computed by hand
  and not measured, with each stat first clamped to the overall range of the
  `shop-wand-variety` table (weights may be tuned):

  ```
  11 + 10*(capacity-3) + 3*(8-castDelay) + (44-recharge) + (mana-60)/4
     + 10*(regeneration-1) + 2*(6-spread) + 3*sum(spell mana cost)/4
  ```

- A loaded spell adds by its mana cost, which rises roughly with power across
  the projectile spells.
- No wand stat moves. Rerolled shops use the same function. Spell, flask and
  perk offers do not change. An open shop in a save keeps its stored prices.
- `SaveCodec.rulesVersion` goes up by one from its value on `main`. If
  `streamed-shop-core` has merged, its save version goes up too. Update the
  digests, version pins, fixtures and docs that move.
- Non-goals: prices of spells, flasks and perks (every modifier spell has mana
  cost 0 and cooldown 0, so spells have no usable measure of worth yet), showing
  stats before purchase (`shop-wand-readout`), discounts, selling, gold income,
  reroll cost.

## Acceptance

These tests call the generator and the price function only and build no worlds.

- [ ] For each stat, improving only that stat step by step never lowers the
  price, and raises it at least once over the table range.
- [ ] Adding a spell never lowers the price, and a dearer spell never costs less
  than a cheaper one in the same slot.
- [ ] A wand at least as good in every stat, with the same spells, never costs
  less. Equal wands cost the same, whatever the slot order.
- [ ] Over a fixed set of shop seeds and levels 1 to 8, every price is in 50 to
  200, and both 50 to 100 and 151 to 200 occur.
- [ ] The strongest wand the level 8 table allows costs at least 190, and the
  weakest the level 1 table allows costs at most 60.
- [ ] Wand stats and all other offers equal those from before the change, by
  digests recorded on unmodified code first.
- [ ] A saved open shop whose wand price differs from the function loads with
  that price. `rulesVersion` is one higher.
- [ ] `## Result` gives the average wand price per level, before and after,
  beside an estimate of the gold a run can have by then. It names the code the
  estimate comes from (veins, vaults, creature drops, boss) and says it is an
  estimate.
- [ ] `## Result` says why no showcase scenario fits (the price appears only in
  the shop panel, which the sandbox does not hold).

## Result

Written at delivery.
